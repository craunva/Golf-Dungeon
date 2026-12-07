extends SceneTree
## Connected runs (a chapter's holes in one walkable space):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_chapter.gd
## Layout (holes placed apart in world space, walkways from each cup to the
## next tee at the cup's height, shifted copies keep the hole, the copy a
## client rebuilds matches the host's), the stage (only the holes near the
## party are built, lights on the hole being played, walkway floor only on
## its own layer), then a solo 3-hole run in main.tscn that switches holes
## in place: same scene, ball on the next tee, hearts carried, the desktop
## camera walks over, the hole behind goes once the party putts. The co-op
## version is test_net's combat run.

var failures := 0
const SAMPLES := ["test_hole", "crypt_sampler", "v_room", "test_hole", "moving_sampler", "crypt_sampler"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var layout := _test_layout()
	_test_routes()
	_test_walk_timer()
	await _test_stage(layout)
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
	return layout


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
	_check(stage.built_indices() == [1, 2] and stage.walks.keys() == [2] and stage.get_child_count() == 3,
			"putting on the new hole frees the one behind and its walkway")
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
	await _wait(func(): return game.hole_index == 1)
	_check(current_scene == game and game.hole == d.chapter.hole(1) and game.strokes == 0 and not game.is_holed,
			"the countdown moves on in the same scene, no reload")
	for i in 4:
		await physics_frame
	_check(game.ball.global_position.distance_to(game.hole.tee + Vector3(0, GolfBall.RADIUS, 0)) < 0.01,
			"the ball waits on the next tee (%s, tee %s)" % [game.ball.global_position, game.hole.tee])
	_check(game.player.is_walking() and game.player.camera.global_position.distance_to(d.chapter.hole(0).cup) < 4.0,
			"the desktop player starts the new hole walking, from the cup just played")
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
	_check(game.stage.built_indices() == [1, 2], "putting on the new hole frees the one behind")
	await _wait(func(): return game.hole_index == 2)
	game.player.end_walk()
	await _wait(func(): return game.combat.rules != null and game.combat.rules.phase == CombatRules.PHASE_PLAYER and game.can_putt())
	_check(game.stage.built_indices() == [1, 2] and game.glance_text().contains("hole 3 of 3"), "the last hole has nothing after it")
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
