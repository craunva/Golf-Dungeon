extends SceneTree
## 9-hole runs (combat phase 2, step 1):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_run.gd
## RunState rules (start hearts per mode, difficulty ramp, hearts carried,
## glory, a fallen teammate back with 1 heart, a wipe or the last hole ends
## the run, round trip), the director making holes on a thread, then real
## solo runs in main.tscn on Test Hole (hearts carry into the next hole, no
## restarts, scoreboard, back to the menu; a wipe ends the run), played with
## RunDirector.walkable off (one scene per hole; connected runs are in
## test_chapter). The co-op run is in test_net (a 2-hole connected run).

var failures := 0
const TEE := Vector3.ZERO
const CUP := Vector3(0, 0, -6)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	HoleGenerator.set_pool([])   # built-in features only: set pieces are test_set_pieces
	_test_state()
	await _test_director_thread()
	await _test_chapter()
	# The scene-per-hole path (RunDirector.walkable off); connected runs are test_chapter.
	RunDirector.walkable = false
	await _test_solo_run()
	await _test_solo_wipe()
	RunDirector.walkable = true
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## A hole of plain rules for the run's golfers, started.
func _hole_rules(run: RunState) -> CombatRules:
	var entries := []
	for p in run.players:
		if not p.gone:
			entries.append(run.entry(p.id, p.name))
	var r := CombatRules.new()
	r.setup(entries, TEE, CUP, 3, [])
	r.start()
	return r


func _next_round(r: CombatRules) -> void:
	r.enemy_phase()
	r.next_round()


func _test_state() -> void:
	for mode in {"easy": 5, "normal": 3, "hard": 1}:
		var run := RunState.new()
		run.setup(mode, [{"id": 1, "name": "A"}], 7)
		_check(run.entry(1, "A").hearts == RunState.MODES[mode] and run.entry(1, "A").max_hearts == RunState.MODES[mode],
				"%s starts with %d hearts" % [mode, RunState.MODES[mode]])
	var run := RunState.new()
	run.setup("normal", [{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], 7)
	var ramp := []
	for i in run.length:
		ramp.append(run.difficulty_for(i))
	_check(ramp == [1, 1, 2, 2, 3, 3, 4, 4, 5] and run.progress_for(0) == 0.0 and run.progress_for(8) == 1.0,
			"9 holes ramp from difficulty 1 to 5 (%s)" % [ramp])

	# Hole 1: A holes in one (glory, already full), B falls into a trap in two rounds and holes.
	var r := _hole_rules(run)
	r.shot_done(1, 1, CUP, true)
	r.shot_done(2, 1, TEE, false, 1, [], 1)
	_next_round(r)
	r.shot_done(2, 2, CUP, true, 1, [], 1)
	_check(run.record_hole(r) and not run.record_hole(r), "a finished hole is recorded once")
	_check(run.player(1).hearts == 3 and run.player(2).hearts == 1, "hearts carry: A full (glory capped), B down to 1")
	_check(run.next() and run.entry(2, "B").hearts == 1 and run.index == 1, "the next hole starts B on 1 heart")

	# Hole 2: B falls for good, A holes: B is back next hole with 1 heart.
	r = _hole_rules(run)
	r.shot_done(1, 1, CUP, true)
	r.shot_done(2, 1, TEE, false, 1, [], 1)
	_check(r.is_finished() and not r.wiped and r.player(2).fallen, "B fell, A holed: not a wipe")
	run.record_hole(r)
	_check(not run.over and run.player(2).hearts == 1 and run.results[1].scores[2].fallen,
			"a teammate who fell comes back for the next hole with 1 heart")
	_check(run.results[1].scores[2].strokes == r.stroke_limit(), "and scores the stroke limit for it")
	run.next()

	# Hole 3: both fall: the run is over.
	r = _hole_rules(run)
	r.player(1).hearts = 1   # a round takes one at most
	r.shot_done(1, 1, TEE, false, 1, [], 1)
	r.shot_done(2, 1, TEE, false, 1, [], 1)
	_check(r.wiped and run.record_hole(r) and run.over and run.wiped and not run.next(), "a wipe ends the run")
	var copy := RunState.from_dict(bytes_to_var(var_to_bytes(run.to_dict())))
	_check(copy.over and copy.wiped and copy.results.size() == 3 and copy.results[0].scores[2].strokes == 4
			and copy.player(2).hearts == run.player(2).hearts, "the run survives a round trip through var_to_bytes")
	var text := copy.scoreboard_text()
	var t := run.totals(1)
	_check(text.contains("Wiped out on hole 3") and text.contains("A: %d strokes over 3 holes" % t.strokes),
			"scoreboard text: result and totals (%s)" % text.replace("\n", " | "))

	# The last hole ends the run too.
	var short := RunState.new()
	short.setup("hard", [{"id": 1, "name": "A"}], 1, 1)
	r = _hole_rules(short)
	r.shot_done(1, 1, CUP, true)
	_check(short.record_hole(r) and short.over and not short.wiped, "finishing the last hole completes the run")


func _test_director_thread() -> void:
	var h := RunState.make_hole(11, 0, 1, 0.0, 9)
	_check(h != null and h.hole_name == "Hole 1 of 9" and h.get_meta("generator").progress == 0.0,
			"run holes come from the generator, named by their place in the run")
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "A"}], null, 11, 3)
	d.advance = func(_h): pass
	await d.start()
	_check(d.state.holes[0] != null and d.state.holes[0].par >= 2, "the director makes the first hole on a thread")
	var t0 := Time.get_ticks_msec()
	while d.state.holes[1] == null and Time.get_ticks_msec() - t0 < 10000:
		await process_frame
	_check(d.state.holes[1] != null and d.state.holes[1].hole_name == "Hole 2 of 3",
			"and makes the next one in the background while the first is played")
	# The step to the next hole asks again for the hole the background thread is making.
	d._prefetch(d.chapter.size())
	t0 = Time.get_ticks_msec()
	while (d._thread != null or d.chapter.size() < 3) and Time.get_ticks_msec() - t0 < 15000:
		await process_frame
	var names := []
	for k in d.chapter.size():
		names.append(d.chapter.hole(k).hole_name)
	_check(names == ["Hole 1 of 3", "Hole 2 of 3", "Hole 3 of 3"], "a hole asked for again while it is being made is placed once, in order (%s)" % [names])
	RunDirector.stop(self)
	await process_frame
	_check(RunDirector.current(self) == null, "stopping the run removes the director")


## Chapters (2026-12-10): 9 random holes then 9 handcrafted ones from the
## chapter file, an 18-hole card, cleared chapters unlock the next.
func _test_chapter() -> void:
	var list := ChapterDef.all()
	_check(not list.is_empty() and list[0].holes.size() == 9 and list[0].placeholder_count() == 0,
			"chapter 1 lists 9 handcrafted holes that all exist")
	var bad := (list[0].holes as Array).filter(func(p):
		var hh := HoleData.load_json(p)
		return hh == null or not HoleValidator.check(hh, false).ok)
	_check(bad.is_empty(), "and each of them loads and passes the builder's check %s" % [bad])
	var c := ChapterDef.from_dict({"id": "t", "title": "Test Crypt", "difficulty": [2, 3], "progress": [0.1, 0.3],
			"holes": ["res://holes/test_hole.json", "res://holes/nope.json"]})
	var run := RunState.new()
	run.setup_chapter(c, "normal", [{"id": 1, "name": "A"}], 5)
	_check(run.length == 18 and run.random_count == 9 and not run.is_polished(8) and run.is_polished(9)
			and run.polished_path(9) == "res://holes/test_hole.json" and run.polished_path(11) == "",
			"a chapter is 9 random holes then 9 handcrafted (empty slots padded)")
	_check(run.difficulty_for(0) == 2 and run.difficulty_for(8) == 3 and is_equal_approx(run.progress_for(8), 0.3)
			and run.difficulty_for(15) == 3, "random holes ramp over the chapter's own range")
	var own := RunState.make_polished("res://holes/test_hole.json", 5, 9, 3, 0.3, 18)
	var ph := RunState.make_polished("res://holes/nope.json", 5, 10, 3, 0.3, 18)
	_check(own and own.hole_name == "Test Hole" and own.par == 2, "a handcrafted hole keeps its name and hand-set par")
	_check(ph and ph.hole_name.begins_with("Placeholder"), "a missing hole becomes a generated placeholder")
	run.title = "Test Crypt"
	_check(run.header().begins_with("Test Crypt") and "of 18" in run.header(), "the HUD header names the chapter")
	# Practice runs keep the chapter's hole numbers (Casey 2026-12-18).
	var full := ChapterDef.from_dict({"id": "t", "title": "Test Crypt", "holes": ["res://holes/test_hole.json", "res://holes/test_hole.json", "res://holes/test_hole.json"]})
	var last := RunState.new()
	last.setup_chapter(full.practice("last"), "normal", [{"id": 1, "name": "A"}], 5)
	var nine := RunState.new()
	nine.setup_chapter(full.practice("back9"), "normal", [{"id": 1, "name": "A"}], 5)
	nine.index = 1
	_check(last.is_practice() and last.hole_number(0) == 18 and last.header().ends_with("hole 18") and not last.header().contains("of"),
			"the last hole alone is numbered as in the chapter: %s" % last.header())
	_check(nine.hole_number(0) == 10 and nine.header().contains("hole 11 (2 of 9)") and not run.is_practice() and run.hole_number(3) == 4,
			"the back nine counts from hole 10: %s" % nine.header())
	# Finish all 18 by plain rules: the card, the title, the round trip.
	for i in 18:
		var r := _hole_rules(run)
		r.shot_done(1, 1, CUP, true)
		run.record_hole(r)
		run.next()
	_check(run.over and not run.wiped and run.result_title() == "Test Crypt cleansed!", "finishing the chapter cleanses it")
	_check(run.results[9].polished and not run.results[8].polished, "results mark the handcrafted holes")
	var copy := RunState.from_dict(run.to_dict())
	_check(copy.is_chapter() and copy.random_count == 9 and copy.title == "Test Crypt", "chapter fields survive the round trip")
	var text := run.scoreboard_text()
	_check(text.count("\n") < 8 and "|" in text, "the 18-hole text card stays a few lines (Out | In)")
	var panel := RunScoreboard.build(run, "footer")
	_check(panel.find_child("CardOut", true, false) != null and panel.find_child("CardIn", true, false) != null,
			"the scoreboard panel is a golf card with Out and In")
	panel.free()
	# Cleared chapters (own file, not the player's).
	var old_path := ChapterDef.progress_path
	ChapterDef.progress_path = "user://test_progress.cfg"
	DirAccess.remove_absolute(ChapterDef.progress_path)
	var two: Array[ChapterDef] = [c, ChapterDef.from_dict({"id": "t2"})]
	_check(ChapterDef.is_unlocked(two, 0) and not ChapterDef.is_unlocked(two, 1), "the second chapter is locked at first")
	# The menu's run row steps from the 9-hole run to chapter 1.
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	menu.step_run_kind(1)
	_check(menu.run_kinds.size() >= 2 and menu._run_label.text.begins_with("Chapter 1"),
			"the menu's run row steps to Chapter 1 (%s)" % menu._run_label.text)
	menu.queue_free()
	await process_frame
	# The director plays random hole 1 into handcrafted hole 2 in one connected space.
	var c2 := ChapterDef.from_dict({"id": "t", "title": "Test Crypt", "random_holes": 1, "difficulty": [1, 1],
			"holes": ["res://holes/test_hole.json"]})
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "A"}], null, 3, 9, c2)
	d.advance = func(_h): pass
	await d.start()
	_check(d.state.holes[0] != null and d.state.holes[0].hole_name.begins_with("Hole 1")
			and d.state.holes[1] != null and d.state.holes[1].hole_name == "Test Hole" and d.chapter.size() >= 2,
			"the director makes the random hole, then places the handcrafted one beside it")
	d.state.length = 2   # finish after the handcrafted hole
	for i in 2:
		var r := _hole_rules(d.state)
		r.shot_done(1, 1, CUP, true)
		d.hole_finished(r)
		if i == 0:
			d.next_in = -1.0
			await d.next_hole()
	_check(d.state.over and ChapterDef.is_unlocked(two, 1) and ChapterDef.is_cleared("t"),
			"clearing the chapter is saved and unlocks the next")
	RunDirector.stop(self)
	await process_frame
	# While hole 1 is played the director keeps making the chapter's later
	# random holes in the background, not only the next walk's (2026-12-21:
	# the walk to the finale's barrow waited on four holes of 1 to 4 s).
	var c4 := ChapterDef.from_dict({"id": "t4", "title": "Test Ahead", "random_holes": 4, "difficulty": [1, 1], "holes": []})
	d = RunDirector.begin(self, "normal", [{"id": 1, "name": "A"}], null, 5, 4, c4)
	d.advance = func(_h): pass
	await d.start()
	var t0 := Time.get_ticks_msec()
	while d.state.holes[3] == null and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	_check(d.state.index == 0 and d.state.holes[3] != null and d.chapter.size() == 4,
			"during hole 1 the chapter's other random holes are all made in the background")
	RunDirector.stop(self)
	DirAccess.remove_absolute(ChapterDef.progress_path)
	ChapterDef.progress_path = old_path
	await process_frame


func _test_hole(_i: int) -> HoleData:
	var h := HoleData.load_json("res://holes/test_hole.json")
	h.hole_name = "Run test hole"
	return h


## Waits for main.tscn with its rules running; returns it (or null).
func _wait_game(old: Node = null, seconds := 10.0) -> Node:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000:
		await physics_frame
		var g := current_scene
		if g and g != old and is_instance_valid(g) and g.get("combat") != null and g.combat.rules != null \
				and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			for i in 5:
				await physics_frame   # the merged floor's collision comes a frame after the hole
			return g
	return null


func _wait(cond: Callable, seconds := 15.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < seconds * 1000:
		await physics_frame
	return cond.call()


func _test_solo_run() -> void:
	var old_delay := RunDirector.next_delay
	RunDirector.next_delay = 0.5
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 3, 2)
	d.hole_source = _test_hole
	d.start()
	var game: Node = await _wait_game()
	_check(game != null, "a solo run loads its first hole in main.tscn")
	if game == null:
		RunDirector.stop(self)
		return
	var cp: CombatPlay = game.combat
	_check(game.glance_text().contains("Normal run  ·  hole 1 of 2") and game.glance_text().contains(CombatPlay.hearts_text(3, 3)),
			"the HUD shows the run and the hearts (%s)" % game.glance_text())
	cp.referee.rules.player(1).hearts = 1   # as if two hearts were lost earlier
	game.take_putt(game.hole.cup - game.ball.global_position, BallPhysics.speed_for_distance(6.90))
	await _wait(func(): return cp.rules.is_finished())
	_check(d.state.results.size() == 1 and game.glance_text().contains("Next hole in"),
			"after the hole the run counts down to the next one (%s)" % game.glance_text().replace("\n", " | "))
	game.is_vr = true   # VR has no Enter: A (or the pause menu's button) moves on
	_check(game.glance_text().contains("A: go now") and cp.continue_label() == "Next hole now",
			"in VR the countdown says A goes now (%s)" % game.glance_text().replace("
", " | "))
	game.is_vr = false
	game.reset_hole()
	_check(game.is_holed and game.strokes == 1, "R does not restart a hole in a run")
	var game2: Node = await _wait_game(game)
	_check(game2 != null and game2.combat.rules.player(1).hearts == 2 and game2.glance_text().contains("hole 2 of 2"),
			"the next hole loads by itself and the hearts carry over (1 + 1 for the hole in one)")
	if game2 == null:
		RunDirector.stop(self)
		RunDirector.next_delay = old_delay
		return
	cp = game2.combat
	game2.take_putt(game2.hole.cup - game2.ball.global_position, BallPhysics.speed_for_distance(6.90))
	await _wait(func(): return cp.rules.is_finished())
	await process_frame
	_check(d.state.over and not d.state.wiped and game2.run_panel != null and game2.run_panel.visible,
			"the last hole ends the run and shows the scoreboard")
	var grid: GridContainer = game2.run_panel.find_child("Grid", true, false)
	_check(grid != null and grid.get_child_count() == 3 * 5, "the scoreboard has a row per hole plus totals and hearts")
	_check(game2.score_text().contains("You: 2 strokes over 2 holes (-2)") and game2.hud_card.plain_text().contains("Run complete"),
			"score text (pause menu) and the hole card show the run")
	cp._unhandled_input(_enter())   # leaves the scene mid-call: must not touch the viewport after
	await _wait(func(): return current_scene and current_scene.scene_file_path == "res://menu.tscn", 5.0)
	_check(RunDirector.current(self) == null and current_scene and current_scene.scene_file_path == "res://menu.tscn",
			"Enter after the run goes back to the hole menu and ends the run")
	RunDirector.next_delay = old_delay
	if current_scene:
		current_scene.queue_free()
	await process_frame


func _test_solo_wipe() -> void:
	var d := RunDirector.begin(self, "hard", [{"id": 1, "name": "You"}], null, 4)
	d.hole_source = _test_hole
	d.start()
	var game: Node = await _wait_game()
	_check(game != null and game.combat.rules.player(1).hearts == 1 and game.glance_text().contains("Hard run"),
			"hard mode starts with 1 heart")
	if game == null:
		RunDirector.stop(self)
		return
	game.combat.referee.shot_done(1, 1, Vector3.ZERO, false, 1, [], 1)   # the ball fell into a trap
	await process_frame
	_check(d.state.over and d.state.wiped and d.next_in < 0.0, "falling on the last heart ends the run, no next hole")
	_check(game.run_panel != null and (game.run_panel.find_child("Title", true, false) as Label).text == "Wiped out on hole 1",
			"the scoreboard says where the run ended")
	game.combat._unhandled_input(_enter())   # Casey's grey screen: Enter after falling on the last hole
	await process_frame
	_check(RunDirector.current(self) == null and current_scene and current_scene.scene_file_path == "res://menu.tscn",
			"Enter on the wiped scoreboard leaves the run for the hole menu without errors")
	await process_frame
	if current_scene:
		current_scene.queue_free()
	await process_frame


func _enter() -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ENTER
	ev.pressed = true
	return ev
