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

	# Hole 1: A holes in one (glory, already full), B falls twice then holes.
	var r := _hole_rules(run)
	r.shot_done(1, 1, CUP, true)
	r.shot_done(2, 1, TEE, false, 2)
	_next_round(r)
	r.shot_done(2, 2, CUP, true)
	_check(run.record_hole(r) and not run.record_hole(r), "a finished hole is recorded once")
	_check(run.player(1).hearts == 3 and run.player(2).hearts == 1, "hearts carry: A full (glory capped), B down to 1")
	_check(run.next() and run.entry(2, "B").hearts == 1 and run.index == 1, "the next hole starts B on 1 heart")

	# Hole 2: B falls for good, A holes: B is back next hole with 1 heart.
	r = _hole_rules(run)
	r.shot_done(1, 1, CUP, true)
	r.shot_done(2, 1, TEE, false, 1)
	_check(r.is_finished() and not r.wiped and r.player(2).fallen, "B fell, A holed: not a wipe")
	run.record_hole(r)
	_check(not run.over and run.player(2).hearts == 1 and run.results[1].scores[2].fallen,
			"a teammate who fell comes back for the next hole with 1 heart")
	_check(run.results[1].scores[2].strokes == r.stroke_limit(), "and scores the stroke limit for it")
	run.next()

	# Hole 3: both fall: the run is over.
	r = _hole_rules(run)
	r.shot_done(1, 1, TEE, false, 3)
	r.shot_done(2, 1, TEE, false, 1)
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
	RunDirector.stop(self)
	await process_frame
	_check(RunDirector.current(self) == null, "stopping the run removes the director")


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
	_check(game2.score_text().contains("You: 2 strokes over 2 holes (-2)") and game2._hud_3d.text.contains("Run complete"),
			"score text (pause menu) and the label over the cup (VR) show the run")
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
	game.combat.referee.shot_done(1, 1, Vector3.ZERO, false, 1)   # the ball fell off
	await process_frame
	_check(d.state.over and d.state.wiped and d.next_in < 0.0, "falling on the last heart ends the run, no next hole")
	_check(game.run_panel != null and (game.run_panel.get_child(0).get_child(0) as Label).text == "Wiped out on hole 1",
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
