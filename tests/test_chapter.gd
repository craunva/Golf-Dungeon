extends SceneTree
## Connected runs (a chapter's holes in one walkable space):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_chapter.gd
## Layout (holes placed apart in world space, walkways from each cup to the
## next tee at the cup's height, shifted copies keep the hole, the copy a
## client rebuilds matches the host's), the stage (finished holes stay with
## the flag down and out of the ball's way, later ones are built between
## holes, only what can be seen is drawn, lights on the hole being played,
## walkway floor only on its own layer), then a solo 3-hole run in main.tscn that switches holes
## in place: same scene, ball on the next tee, hearts carried, the desktop
## camera walks over, the hole behind stays. The co-op
## version is test_net's combat run.

var failures := 0
const SAMPLES := ["test_hole", "crypt_sampler", "v_room", "test_hole", "moving_sampler", "crypt_sampler"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var layout := _test_layout()
	_test_routes()
	_test_no_room()
	_test_walk_timer()
	_test_view()
	await _test_stage(layout)
	await _test_arrangement()
	await _test_solo_run()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _sample(i: int) -> HoleData:
	return HoleData.load_json("res://holes/%s.json" % SAMPLES[i % SAMPLES.size()])


func _test_layout() -> ChapterLayout:
	var layout := ChapterLayout.new()
	var t0 := Time.get_ticks_msec()
	for i in SAMPLES.size():
		_check(layout.place_next(_sample(i)) != null, "hole %d (%s) placed" % [i + 1, SAMPLES[i]])
	var ms := Time.get_ticks_msec() - t0
	_check(layout.size() == SAMPLES.size() and layout.connectors.size() == SAMPLES.size() - 1 and ms < 3000,
			"six holes and five walkways in %d ms" % ms)
	# Holes keep HOLE_GAP empty cells between them.
	var apart := true
	for a in layout.size():
		for b in range(a + 1, layout.size()):
			for ca in layout.placements[a].cells:
				for cb in layout.placements[b].cells:
					if maxi(absi(ca.x - cb.x), absi(ca.y - cb.y)) <= ChapterLayout.HOLE_GAP:
						apart = false
	_check(apart, "no two holes come within %d cells of each other" % ChapterLayout.HOLE_GAP)
	# Walkways: a 4-way chain from beside the last hole to behind the next tee, clear of every hole.
	var walks_ok := true
	var level_ok := true
	var all_cells := {}
	for p in layout.placements:
		for c in p.cells:
			all_cells[c] = true
	for con in layout.connectors:
		var cells: Array = con.cells
		var chain: Array = [con.enter] + cells + [con.exit]
		for k in chain.size() - 1:
			var d: Vector2i = chain[k + 1] - chain[k]
			walks_ok = walks_ok and absi(d.x) + absi(d.y) == 1
		for c in cells:
			walks_ok = walks_ok and not all_cells.has(c)
		var prev: HoleData = layout.hole(con.from)
		var nxt: HoleData = layout.hole(con.to)
		walks_ok = walks_ok and layout.placements[con.from].cells.has(con.enter) and layout.placements[con.to].tee_cell == con.exit
		level_ok = level_ok and is_equal_approx(ChapterLayout.level_y(con.level), prev.cup.y) and is_equal_approx(nxt.tee.y, prev.cup.y)
	_check(walks_ok, "each walkway runs cell to cell from the last hole to the next tee, through no hole")
	# Sensible routes: never far longer than the straight line from cup to tee.
	var short := true
	var worst := ""
	for con in layout.connectors:
		var a: Vector3 = layout.hole(con.from).cup
		var b: Vector3 = layout.hole(con.to).tee
		var straight := Vector2(a.x - b.x, a.z - b.z).length() / TileCatalog.CELL
		if con.cells.size() > straight + 3.0:
			short = false
			worst = "%d cells for %.1f" % [con.cells.size(), straight]
	_check(short, "every walkway is at most 3 cells longer than the straight cup-to-tee line %s" % worst)
	_check(level_ok, "each walkway is at the last cup's height, and so is the next tee")
	var pts := layout.walk_points(1)
	_check(pts.size() >= 4 and pts[0] == layout.hole(0).cup and pts[-1] == layout.hole(1).tee, "the walk goes from cup 1 to tee 2")
	# A placed hole is the same hole, moved.
	var src := _sample(1)
	var w := layout.hole(1)
	var o: Vector3i = layout.placements[1].offset
	var moved := Vector3(o.x * TileCatalog.CELL, o.y * TileCatalog.STEP, o.z * TileCatalog.CELL)
	_check(w.tiles.size() == src.tiles.size() and w.objects.size() == src.objects.size() and w.par == src.par
			and w.tee.is_equal_approx(src.tee + moved) and w.cup.is_equal_approx(src.cup + moved),
			"a placed hole keeps its tiles, objects and par, tee and cup moved by its offset %s" % o)
	_check(HoleValidator.check(w).errors.is_empty(), "it still validates")
	var sculpted := ChapterLayout.shifted(HoleData.load_json("res://holes/sculpt_sampler.json"), Vector3i(3, 2, -5))
	var sq_src: Dictionary = HoleData.load_json("res://holes/sculpt_sampler.json").sculpt[0]
	_check(sculpted.sculpt[0].x == sq_src.x + 3 * Sculpt.PER_CELL and is_equal_approx(sculpted.sculpt[0].h[0], sq_src.h[0] + 1.0),
			"small floor squares move by whole cells and height steps")
	# A client rebuilds the same chapter from the plan and each hole's own JSON.
	var copy := ChapterLayout.from_dict(layout.to_dict())
	var same := copy.connectors.size() == layout.connectors.size()
	for i in layout.size():
		same = same and copy.add_source(i, layout.sources[i]) and copy.hole(i).to_json() == layout.hole(i).to_json()
	_check(same and copy.walk_points(2) == layout.walk_points(2), "a client's copy (plan + holes' own JSON) matches the host's world holes")
	# A guest hears only where a hole stands; what it covers comes from the hole.
	var cells_same := true
	for i in layout.size():
		var mine: Array = copy.placements[i].get("cells", [])
		var theirs: Array = layout.placements[i].cells
		cells_same = cells_same and mine.size() == theirs.size() and theirs.all(func(c): return mine.has(c))
	_check(cells_same, "and knows which cells each hole covers")
	var again := ChapterLayout.from_dict(layout.to_dict())
	again.add_source(0, layout.sources[0])
	again.merge_dict(layout.to_dict())
	_check(again.placements[0].has("cells") and not again.placements[1].has("cells"), "also after the plan arrives again, and only for holes it has")
	var far := ForgeFar.make(7)
	root.add_child(far)
	far.show_round(again.hole(0).tee, again)
	_check(is_equal_approx(far.lake_y, again.hole(0).min_floor_y() - MoltenLake.BELOW), "the forge's far cavern draws on a guest who has only one hole yet")
	far.free()
	return layout


## A hole that fits nowhere must not end the run (2026-12-24: chapter 1 runs
## that stopped for good at hole 10).
func _test_no_room() -> void:
	var layout := ChapterLayout.new()
	layout.place_next(_sample(0))
	var ring := {}
	for c: Vector2i in layout.placements[0].cells:
		for x in range(-2, 3):
			for z in range(-2, 3):
				if maxi(absi(x), absi(z)) == 2:
					ring[c + Vector2i(x, z)] = true
	for c in layout.placements[0].cells:
		for x in range(-1, 2):
			for z in range(-1, 2):
				ring.erase(c + Vector2i(x, z))
	layout.blocked_extra = ring   # shut in all round
	_check(layout.copy().plan_next(_sample(1)) == null, "a cup shut in all round has no way on to a next hole")
	var asked := [0]
	var got: Variant = RunDirector.place(layout.copy(), _sample(1), false, func(_k: int) -> HoleData:
		asked[0] += 1
		return _sample(1))
	_check(got is Dictionary and asked[0] == 3, "a run tries other holes there, then puts one down all the same")
	if got is Dictionary:
		layout.add(got)
		var clear := true
		for c in layout.placements[1].cells:
			clear = clear and not ring.has(c) and not layout.placements[0].cells.has(c)
		_check(clear and layout.connector_to(1).is_empty() and layout.walk_points(1).size() < 2, "clear of everything, with no walk to it")
	# Waiting for a thread that reads a mesh (leaving a run while a barrow is
	# made): this stood still for good (2026-12-24).
	var t := Thread.new()
	t.start(func() -> int:
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
		return m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size())
	_check(int(ThreadJoin.wait(t)) == 24, "the game can wait for a thread that reads a mesh")
	# A hole far out in the world keeps its tiles when copied: a co-op guest
	# lost them, and the valley's ground lay over its greens (2026-12-24).
	var far_out := ChapterLayout.shifted(_sample(0), Vector3i(0, 0, -400))
	var back := ChapterLayout.shifted(far_out, Vector3i(0, 0, 400))
	_check(far_out.tiles.size() == _sample(0).tiles.size() and back.tiles.size() == far_out.tiles.size() and far_out.tiles[0].z != back.tiles[0].z,
			"a hole far out in the world is copied whole")
	# A walk leaves only where the green's floor reaches the side (2026-12-24).
	var bend := HoleData.new()
	bend.theme = "dungeon"
	bend.add_tile("tee", 0, 0, 0)
	bend.add_tile("curve", 0, 0, -1)
	bend.refresh()
	var shut := ChapterLayout.shut_sides(bend, [Vector2i(0, 0), Vector2i(0, -1)])
	var plain := ChapterLayout.DIRS4.filter(func(d): return shut.has([Vector2i(0, 0), d]))
	var bent := ChapterLayout.DIRS4.filter(func(d): return shut.has([Vector2i(0, -1), d]))
	_check(plain.is_empty() and bent.size() == 2, "a walk may not leave by a curve's two outer sides (%s)" % [bent])
	# A barrow's door may not open into a pocket its own walls close off.
	var door := {"cell": Vector2i.ZERO, "dir": Vector2i(0, 1)}
	var walls := {}
	for i in range(-3, 4):
		for e: Vector2i in [Vector2i(i, 0), Vector2i(i, 6), Vector2i(-3, 3 + i), Vector2i(3, 3 + i)]:
			walls[e] = true
	var open := walls.duplicate()
	open.erase(Vector2i(3, 4))
	var none := ChapterLayout.new()
	_check(not MoundPlan._leads_out(none, [0], door, [walls]) and MoundPlan._leads_out(none, [0], door, [open]),
			"a door into a closed pocket leads nowhere, one with a gap in the wall leads out")


## Route finding (2026-12-03: walkways sometimes looped round the far side
## of a hole): the walk may start from any free cell near the cup and reach
## the tee from behind or a side, and the cheapest whole walk wins.
func _test_routes() -> void:
	var blocked := {}
	for z in range(-3, 4):
		blocked[Vector2i(0, z)] = true   # a wall from z -3 to 3 at x 0
	var one := ChapterLayout.find_path(Vector2i(-1, 0), Vector2i(1, 0), blocked)
	_check(one.size() == 11 and one[0] == Vector2i(-1, 0) and one[-1] == Vector2i(1, 0),
			"one start, one target: round the end of the wall (%d cells)" % one.size())
	var two := ChapterLayout.find_path_to({Vector2i(-1, 0): 0.0, Vector2i(1, 2): 1.0}, {Vector2i(1, 0): 0.0}, blocked)
	_check(two.path.size() == 3 and two.path[0] == Vector2i(1, 2) and is_equal_approx(two.cost, 3.0),
			"two starts: the one already on the right side wins, its extra cost counted (cost %.1f)" % two.cost)
	var side := ChapterLayout.find_path_to({Vector2i(-1, 0): 0.0}, {Vector2i(1, 0): 0.0, Vector2i(-1, 2): 1.5}, blocked)
	_check(side.path[-1] == Vector2i(-1, 2) and is_equal_approx(side.cost, 3.5),
			"a near target with a side cost beats a far one behind a wall")
	# Exits: a cup at the end of a lane can be left on either side.
	var lane := {"cells": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)], "cup_cell": Vector2i(0, 0)}
	var exits: Array = ChapterLayout._exit_cells(lane, {Vector2i(0, 0): true, Vector2i(0, 1): true, Vector2i(0, 2): true})
	var cells := exits.map(func(e): return e.cell)
	_check(cells.has(Vector2i(-1, 0)) and cells.has(Vector2i(1, 0)) and cells.has(Vector2i(0, -1)) and is_zero_approx(exits[0].cost),
			"the walk may leave a lane's cup on either side or off its end")
	_check(not cells.has(Vector2i(0, 3)) and not cells.has(Vector2i(1, 3)), "but not from the far end of the hole")


## The last-golfer timer is fair to walkers (2026-12-03): on a connected
## run's later holes a golfer who has not reached their ball gets the walk
## allowance instead of 30 s, and the 30 s start fresh once they arrive.
func _test_walk_timer() -> void:
	var h := HoleData.load_json("res://holes/test_hole.json")
	var ref := CombatReferee.new()
	root.add_child(ref)
	ref.setup([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], h, 3, [], Vector3.INF, true)
	ref.start()
	ref.arrived(1)
	ref.shot_started(1)
	ref.shot_done(1, ref.rules.round, h.tee + Vector3(0, 0, -1), false)
	var st := ref.state()
	_check(st.timer_id == 2 and st.timer_walk and is_equal_approx(st.timer, CombatReferee.walk_grace),
			"B still walking: B gets the %d s walk allowance, not the 30 s timer" % CombatReferee.walk_grace)
	ref._process(5.0)
	ref.arrived(2)
	st = ref.state()
	_check(st.timer_id == 2 and not st.timer_walk and is_equal_approx(st.timer, CombatReferee.last_golfer_time),
			"B arrives: the 30 s stroke timer starts fresh")
	ref.queue_free()
	var plain := CombatReferee.new()
	root.add_child(plain)
	plain.setup([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], h, 3, [])
	plain.start()
	plain.shot_started(1)
	plain.shot_done(1, plain.rules.round, h.tee + Vector3(0, 0, -1), false)
	st = plain.state()
	_check(st.timer_id == 2 and not st.timer_walk and is_equal_approx(st.timer, CombatReferee.last_golfer_time),
			"a hole nobody walks to (the first, single holes) keeps the plain 30 s timer")
	plain.queue_free()


## StageView on a small made-up barrow: a 5 x 5 room with one door north, hole
## 0 inside, hole 1 out of doors to the north, hole 2 to the south.
func _test_view() -> void:
	var lay := ChapterLayout.new()
	var h := HoleData.load_json("res://holes/test_hole.json")
	var cells := ChapterLayout.footprint(h)
	for z in [0, -40, 40]:
		lay.holes[lay.holes.size()] = ChapterLayout.shifted(h, Vector3i(-cells[0].x, 0, z - cells[0].y))
	var room: Array = []
	var shell: Array = []
	for x in range(-4, 5):
		for z in range(-4, 5):
			(room if maxi(absi(x), absi(z)) <= 2 else shell).append(Vector2i(x, z))
	lay.scenery.append({"kind": "mound", "id": "m", "holes": [0], "room": room, "shell": shell, "ceil_y": 3.0, "floor_y": 0.0,
			"door": {"cell": Vector2i(0, -2), "dir": Vector2i(0, -1), "cells": [Vector2i(0, -3), Vector2i(0, -4)]}, "entrance": {}})
	var v := StageView.new()
	v.look(lay, Vector3(4, 1.6, -4))
	_check(v.inside == "m" and v.sees_room("m") and v.sees_hole(0, false, true) and not v.outdoors and not v.sees_hole(1, true, true),
			"in a corner of a barrow its own holes are drawn, nothing outside")
	v.look(lay, Vector3(0, 1.6, 2))
	_check(v.outdoors and v.sees_outside_of("m") and v.sees_hole(1, false, true), "facing its door the world outside is")
	v.look(lay, Vector3(0, 1.6, 30))
	_check(v.inside == "" and v.sees_outside_of("m") and not v.sees_room("m") and not v.sees_hole(0, true, true),
			"from behind the barrow only its outside is drawn")
	v.look(lay, Vector3(0, 1.6, -20))
	_check(v.sees_room("m"), "through the open door the room is")
	var was: float = StageView.far_setting()
	ProjectSettings.set_setting(StageView.FAR_SETTING, 20.0)
	v.look(lay, Vector3(0, 1.6, 75))
	_check(v.sees_hole(2, false, true) and not v.sees_hole(1, false, true) and v.sees_hole(1, true, true),
			"on Quest a kept hole far off is not drawn, one near the party always is")
	ProjectSettings.set_setting(StageView.FAR_SETTING, was)


func _test_stage(layout: ChapterLayout) -> void:
	var world := Node3D.new()
	root.add_child(world)
	var stage := ChapterStage.new()
	stage.layout = layout
	stage.theme = HoleTheme.get_theme("dungeon")
	world.add_child(stage)
	var b0 := stage.show_hole(0)
	_check(stage.built_indices() == [0, 1] and stage.walks.keys() == [1] and b0.has("cup_sensor"),
			"at hole 1 holes 1 and 2 and the walkway between are built")
	stage.show_hole(1)
	_check(stage.built_indices() == [0, 1, 2] and stage.walks.size() == 2, "moving on keeps the hole just left and builds the next")
	stage.drop_behind()
	await process_frame
	_check(stage.built_indices() == [0, 1, 2] and stage.walks.keys() == [1, 2], "putting on the new hole leaves the one behind standing, and its walkway")
	var solid := func(k: int) -> bool:
		return (stage.built[k].holder as Node).find_children("*", "CollisionObject3D", true, false).any(
				func(c): return (c.collision_layer & GolfBall.SOLID_MASK) != 0)
	var feet: bool = (stage.built[0].holder as Node).find_children("*", "CollisionObject3D", true, false).any(
			func(c): return (c.collision_layer & HoleBuilder.FLOOR_LAYER) != 0)
	_check(not solid.call(0) and feet and solid.call(1) and solid.call(2), "a finished hole is out of the ball's way but can still be walked on")
	_check((stage.built[0].root as Node).has_node("FlagDown") and not (stage.built[1].root as Node).has_node("FlagDown"),
			"and its flag lies on the green")
	var left := 0
	for n in (stage.built[0].root as Node).get_children():
		if n is MeshInstance3D and n.visible and n.mesh is ArrayMesh:
			left += 1 if n.has_meta(HoleBuilder.FLAG_META) else 0
	_check(left == 0, "nothing of it is left standing in the cup")
	while stage._build_ahead():
		pass
	_check(stage.built_indices() == range(layout.size()) and not solid.call(4), "the pause between holes builds every hole made so far")
	# Boxes that are only shadows (TileKit.shadow_box) must never be drawn: with
	# casting switched off they showed as rainbow stripes (Casey, 2026-12-26).
	var boxes := func(k: int) -> Array:
		return (stage.built[k].holder as Node).find_children("*", "GeometryInstance3D", true, false).filter(
				func(g): return g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	var hidden := func(k: int) -> bool:
		return not boxes.call(k).is_empty() and boxes.call(k).all(func(g): return not g.visible)
	var shown := func(k: int) -> bool:
		return not boxes.call(k).is_empty() and boxes.call(k).all(func(g): return g.visible)
	_check(shown.call(1) and hidden.call(0) and hidden.call(4), "holes away from the party hide their shadow boxes instead of drawing them")
	stage.active = 3
	stage._sync_shadows()
	_check(shown.call(4) and hidden.call(1), "and they cast again once the party gets there")
	stage.active = 1
	stage._sync_shadows()
	# Without keeping (as in the handcrafted half) only the holes near the party stand.
	ChapterStage.keep_all = false
	stage.show_hole(1)
	stage.drop_behind()
	await process_frame
	_check(stage.built_indices() == [1, 2] and stage.walks.keys() == [2], "where holes are not kept the one behind goes, and its walkway")
	ChapterStage.keep_all = true
	var lit := []
	for k in stage.built_indices():
		for l in (stage.built[k].holder as Node).find_children("*", "OmniLight3D", true, false):
			if (l as Light3D).visible:
				lit.append(k)
	_check(not lit.is_empty() and lit.all(func(k): return k == 1), "only the hole being played has its torches lit")
	for i in 3:
		await physics_frame
	var con: Dictionary = layout.connector_to(2)
	var p := ChapterLayout.cell_centre(con.cells[con.cells.size() / 2], con.level)
	var space := world.get_world_3d().direct_space_state
	var y := HoleBuilder.floor_below(space, p.x, p.z, p.y + 1.0, p.y, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)
	_check(is_equal_approx(snappedf(y, 0.001), p.y), "the VR player finds the walkway floor at its height (%.3f)" % y)
	_check(is_nan(HoleBuilder.floor_below(space, p.x, p.z, p.y + 1.0, p.y)), "combat zones and the ball's floor probe do not see it")
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN, GolfBall.SOLID_MASK)
	_check(space.intersect_ray(q).is_empty(), "the ball cannot land on a walkway")
	world.queue_free()
	await process_frame


## Hand-arranged handcrafted holes (the chapter map, 2026-12-10): turned
## copies match turning the hole, walkways between arranged holes ramp when
## the ends differ in height, a chapter run puts the block where the
## arrangement says relative to its first hole, clients rebuild turned holes,
## and saving the arrangement keeps the rest of the chapter file.
func _test_arrangement() -> void:
	var h := _sample(1)   # crypt sampler: tiles, objects, a ramp
	var w := ChapterLayout.placed(h, Vector3i(3, 2, -4), 1)
	var want_cup := TileCatalog.rotate_point(Vector2(h.cup.x, h.cup.z), 90) + Vector2(6, -8)
	var want_tee := TileCatalog.rotate_point(Vector2(h.tee.x, h.tee.z), 90) + Vector2(6, -8)
	_check(Vector2(w.cup.x, w.cup.z).distance_to(want_cup) < 0.01 and is_equal_approx(w.cup.y, h.cup.y + 1.0)
			and Vector2(w.tee.x, w.tee.z).distance_to(want_tee) < 0.01, "a turned, moved copy has its cup and tee where turning the hole puts them")
	var td := w.tee_direction()
	var hd := h.tee_direction().rotated(Vector3.UP, PI / 2)
	_check(td.distance_to(hd) < 0.01 and w.tiles.size() == h.tiles.size() and w.objects.size() == h.objects.size(),
			"its tee faces the turned way and keeps every tile and object")
	var back := ChapterLayout.placed(ChapterLayout.placed(h, Vector3i.ZERO, 1), Vector3i.ZERO, 3)
	_check(back.cup.distance_to(h.cup) < 0.01 and ChapterLayout.footprint(back).size() == ChapterLayout.footprint(h).size(),
			"four quarter turns bring it back")
	# An auto arrangement of four holes, then hole 3 turned and raised.
	var hs: Array = [_sample(0), _sample(1), _sample(2), _sample(4)]
	var arr := ChapterArrangement.auto(hs)
	var plan := arr.plan(hs)
	var walks := 0
	for e in plan.holes:
		walks += 0 if (e.walk as Dictionary).is_empty() else 1
	_check(arr.entries.size() == 4 and walks == 3 and plan.problems.is_empty(), "auto arrangement: four holes, three walkways, no problems")
	arr.entries[2].offset += Vector3i(0, 2, 0)
	arr.entries[2].rot = 1
	plan = arr.plan(hs)
	var w2: Dictionary = plan.holes[2].walk
	_check(not w2.is_empty() and int(w2.level_to) == int(plan.holes[2].tee_level) and int(w2.level) == int(plan.holes[1].cup_level)
			and int(w2.level_to) != int(w2.level), "a raised hole's walkway ramps from the last cup's height to its tee")
	var ramp_ok := true
	for k in (w2.cells as Array).size():
		var y := ChapterLayout.walk_height(w2, k)
		ramp_ok = ramp_ok and y > minf(ChapterLayout.level_y(w2.level), ChapterLayout.level_y(w2.level_to)) - 0.001 \
				and y < maxf(ChapterLayout.level_y(w2.level), ChapterLayout.level_y(w2.level_to)) + 0.001
	_check(ramp_ok, "walkway heights stay between its two ends")
	# Overlap: hole 4 straight on top of hole 3 at the same height.
	var clash := arr.copy()
	clash.entries[3] = clash.entries[2].duplicate()
	_check(clash.plan(hs).problems.any(func(p): return String(p.text).contains("overlap")), "two holes in the same place are flagged")
	var over := arr.copy()
	over.entries[3] = {"offset": arr.entries[2].offset + Vector3i(0, 8, 0), "rot": arr.entries[2].rot}
	_check(not over.plan(hs).problems.any(func(p): return String(p.text).contains("overlap")), "a hole 4 m above another is not")
	# In a run: two chained holes, then the arranged block.
	var layout := ChapterLayout.new()
	layout.set_arranged(2, plan.holes)
	var ok := true
	for i in 2:
		ok = ok and layout.place_next(_sample(3 + i)) != null
	for k in 4:
		ok = ok and layout.place_next(hs[k]) != null
	_check(ok and layout.size() == 6 and layout.block_set, "two chained holes then four arranged ones are placed")
	var rel_ok := true
	for k in 4:
		var got: Vector3i = layout.placements[2 + k].offset - layout.placements[2].offset
		var want: Vector3i = arr.entries[k].offset - arr.entries[0].offset
		rel_ok = rel_ok and got == want and int(layout.placements[2 + k].rot) == int(arr.entries[k].rot)
	_check(rel_ok, "arranged holes keep their places and turns relative to each other")
	var con2: Dictionary = layout.connector_to(2)
	_check(not con2.is_empty() and is_equal_approx(ChapterLayout.level_y(con2.level), layout.hole(1).cup.y)
			and is_equal_approx(layout.hole(2).tee.y, layout.hole(1).cup.y), "the block is joined to the last random hole by a flat walk at its cup's height")
	var con4: Dictionary = layout.connector_to(4)
	_check(not con4.is_empty() and int(con4.level_to) - int(con4.level) == int(w2.level_to) - int(w2.level)
			and con4.exit == layout.placements[4].tee_cell, "an arranged walkway goes with its block and still ramps")
	var pts := layout.walk_points(4)
	_check(pts.size() >= 3 and is_equal_approx(pts[-1].y, layout.hole(4).tee.y), "walk points end on the raised tee")
	var block_clear := true
	for a in range(2, 6):
		for c in layout.placements[a].cells:
			for b in 2:
				for cb in layout.placements[b].cells:
					if maxi(absi(c.x - cb.x), absi(c.y - cb.y)) <= ChapterLayout.HOLE_GAP:
						block_clear = false
	_check(block_clear, "the block keeps clear of the random holes")
	# A client rebuilds the turned hole from its own JSON.
	var client := ChapterLayout.from_dict(layout.to_dict())
	for i in layout.size():
		client.add_source(i, layout.sources[i])
	_check(client.hole(4).cup.distance_to(layout.hole(4).cup) < 0.01 and int(client.connectors[3].get("level_to", -99)) == int(layout.connectors[3].level_to),
			"a client's copy of a turned hole and a ramped walkway match the host's")
	# A ramped walkway is walkable at its height.
	var world := Node3D.new()
	root.add_child(world)
	var walk := ChapterStage.build_walkway(con4, HoleTheme.get_theme("dungeon"))
	world.add_child(walk)
	for i in 3:
		await physics_frame
	var mid: int = (con4.cells as Array).size() / 2
	var p := ChapterLayout.cell_centre(con4.cells[mid], 0)
	var want_y := ChapterLayout.walk_height(con4, mid)
	var y := HoleBuilder.floor_below(world.get_world_3d().direct_space_state, p.x, p.z, want_y + 1.5, want_y - 1.5, ChapterStage.WALK_LAYER)
	_check(absf(y - want_y) < 0.05, "a ramped walkway's floor is at the ramp's height (%.2f, want %.2f)" % [y, want_y])
	world.queue_free()
	await process_frame
	# Saving keeps the rest of the chapter file.
	var tmp := "user://test_chapter_arrangement.json"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(FileAccess.get_file_as_string("res://chapters/chapter_1.json"))
	f.close()
	var def := ChapterDef.load_file(tmp)
	var arr9 := ChapterArrangement.new()
	for k in 9:
		arr9.entries.append({"offset": Vector3i(k * 8, k % 2, 0), "rot": k % 4})
	_check(def.save_arrangement(arr9) == OK, "arrangement saved")
	var again := ChapterDef.load_file(tmp)
	var text := FileAccess.get_file_as_string(tmp)
	_check(again.arrangement != null and again.arrangement.entries[5].offset == Vector3i(40, 1, 0) and again.arrangement.entries[3].rot == 3
			and again.holes == def.holes and again.title == def.title and text.contains("\"difficulty\": [1, 4]")
			and text.contains("{\"offset\": [40, 1, 0], \"rot\": 1}"),
			"it loads back with the same holes and title, numbers still whole")
	var sub := again.subset(6)
	_check(sub.holes.size() == 3 and sub.random_holes == 0 and sub.arrangement.entries.size() == 3 and sub.id == "",
			"a test play from hole 16 has three holes, no random half and saves nothing")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))


func _hole(i: int) -> HoleData:
	var h := HoleData.load_json("res://holes/test_hole.json")
	h.hole_name = "Chapter test %d" % (i + 1)
	return h


func _test_solo_run() -> void:
	var old_delay := RunDirector.next_delay
	RunDirector.next_delay = 0.3
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 3, 3)
	d.hole_source = _hole
	d.start()
	var game: Node = await _wait_rules(null)
	_check(game != null and game.chapter == d.chapter and game.stage.built_indices() == [0, 1],
			"a connected run loads main.tscn once with holes 1 and 2 built")
	if game == null:
		RunDirector.stop(self)
		RunDirector.next_delay = old_delay
		return
	var cp: CombatPlay = game.combat
	cp.referee.rules.player(1).hearts = 2
	var old_id := cp.get_instance_id()
	var old_marks := cp._marks_root.get_instance_id()
	game.take_putt(game.hole.cup - game.ball.global_position, BallPhysics.speed_for_distance(6.90))
	for i in 3:
		await process_frame
	var stand: Vector3 = game.player._putt_stand.get("pos", Vector3.INF)
	await _wait(func(): return game.hole_index == 1)
	_check(current_scene == game and game.hole == d.chapter.hole(1) and game.strokes == 0 and not game.is_holed,
			"the countdown moves on in the same scene, no reload")
	for i in 4:
		await physics_frame
	_check(game.ball.global_position.distance_to(game.hole.tee + Vector3(0, GolfBall.RADIUS, 0)) < 0.01,
			"the ball waits on the next tee (%s, tee %s)" % [game.ball.global_position, game.hole.tee])
	# Casey (2026-12-18): a desktop player walks on from where they putted
	# once the ball stops, so the next hole starts them there (or, if the cup
	# took the ball before it ever rested, from the follow cam by the cup).
	var wp: Vector3 = game.player.walker_position()
	_check(game.player.is_walking() and (Vector2(wp.x - stand.x, wp.z - stand.z).length() < 0.3 or game.player.camera.global_position.distance_to(d.chapter.hole(0).cup) < 4.0),
			"the desktop player starts the new hole walking, from where they putted (%s, stood %s)" % [wp, stand])
	_check(game.stage.built_indices() == [0, 1, 2] and game.stage.walks.size() == 2, "the hole left, this one and the next are built")
	await _wait(func(): return game.combat.get_instance_id() != old_id and game.combat.rules != null and game.combat.rules.phase == CombatRules.PHASE_PLAYER)
	_check(instance_from_id(old_id) == null, "the last hole's rules went")
	_check(game.combat.rules.player(1).hearts == 3, "hearts carried (2 + 1 for the hole in one)")
	_check(instance_from_id(old_marks) == null and is_instance_valid(game.combat._marks_root),
			"the last hole's zone marks went with it")
	# Walk the walkway a little: the walker keeps to its floor.
	var dp: Node = game.player
	var from: Vector3 = dp.walker_position()
	for i in 135:
		dp.step_walk(Vector2(0, 1), false, 1.0 / 90.0)
		await physics_frame
	var at: Vector3 = dp.walker_position()
	_check(Vector2(at.x - from.x, at.z - from.z).length() > 2.5 and absf(at.y - from.y) < 0.6,
			"the desktop player walks along the walkway (%.2f m from %s to %s)" % [Vector2(at.x - from.x, at.z - from.z).length(), from, at])
	_check(not game.player_near_ball() or game.combat.arrived_sent, "arrival is only reported near the ball")
	dp.toggle_walk()
	await _wait(func(): return game.can_putt() and game.player_near_ball() and game.combat.arrived_sent, 8.0)
	_check(not dp.is_walking() and game.can_putt() and game.combat.arrived_sent,
			"Tab goes back to the ball, the player counts as arrived and the ball can be putted")
	game.take_putt(game.hole.cup - game.ball.global_position, BallPhysics.speed_for_distance(6.90))
	await process_frame
	_check(game.stage.built_indices() == [0, 1, 2] and (game.stage.built[0].root as Node).has_node("FlagDown"), "putting on the new hole leaves the one behind, flag down")
	await _wait(func(): return game.hole_index == 2)
	game.player.end_walk()
	await _wait(func(): return game.combat.rules != null and game.combat.rules.phase == CombatRules.PHASE_PLAYER and game.can_putt())
	_check(game.stage.built_indices() == [0, 1, 2] and game.glance_text().contains("hole 3 of 3"), "the last hole has nothing after it")
	for i in 4:
		await physics_frame
	game.take_putt(game.hole.cup - game.ball.global_position, BallPhysics.speed_for_distance(6.90))
	await _wait(func(): return d.state.over)
	await process_frame
	_check(d.state.over and game.run_panel != null, "the run ends with the scoreboard after hole 3 (%s, %s)" % [game.ball.global_position, game.glance_text()])
	RunDirector.stop(self)
	RunDirector.next_delay = old_delay
	current_scene.queue_free()
	await process_frame


func _wait_rules(old: Node, seconds := 10.0) -> Node:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000:
		await physics_frame
		var g := current_scene
		if g and g != old and g.get("combat") != null and g.combat.rules != null and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			for i in 5:
				await physics_frame
			return g
	return null


func _wait(cond: Callable, seconds := 15.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < seconds * 1000:
		await physics_frame
	return cond.call()
