extends SceneTree
## Combat slice tests:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_combat.gd
## The rules (hearts, zones, falls, stroke limit, fallen and revive, glory,
## wipes, clear conditions, rune caster aim, stale reports), the referee's
## timing (enemy phase, last-golfer timer), enemy placement on generated and
## hand-made holes, the cutout pictures, and real play in main.tscn: a ball
## resting in a slime's zone loses a heart in the enemy phase, a putt into a
## cutout knocks it over and bounces back, holing out scores par, and a solo
## golfer at 1 heart falls and the hole ends.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_rounds()
	_test_damage()
	_test_fallen_and_revive()
	_test_finish_and_marks()
	_test_clear_either()
	_test_caster_aim()
	_test_refused()
	_test_round_trip()
	await _test_referee()
	_test_placement()
	_test_pictures()
	await _test_solo_zone_and_hole()
	await _test_knockdown()
	await _test_solo_fall()
	await _test_menu_toggle()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


const CUP := Vector3(0, 0, -10)


func _rules(n := 2, enemies: Array = [], hearts := 3, clear := CombatRules.Clear.HOLE_OUT) -> CombatRules:
	var r := CombatRules.new()
	var entries := []
	for i in n:
		entries.append({"id": [1, 5, 9][i], "name": ["A", "B", "C"][i]})
	r.setup(entries, Vector3.ZERO, CUP, 3, enemies, hearts, clear)
	return r


func _slime(pos: Vector3, id := 1) -> Dictionary:
	return {"id": id, "kind": CombatRules.SLIME, "pos": pos}


func _test_rounds() -> void:
	var r := _rules(2, [_slime(Vector3(0, 0, -5))])
	_check(r.phase == CombatRules.PHASE_WAITING and not r.can_shoot(1), "nobody putts until everyone has loaded")
	r.start()
	_check(r.phase == CombatRules.PHASE_PLAYER and r.can_shoot(1) and r.can_shoot(5), "player phase: everyone may putt at once")
	_check(r.marks.size() == 1 and r.marks[0].radius == CombatRules.SLIME_RADIUS and r.marks[0].color == "red",
			"the slime marks a red circle round itself before anyone putts")
	_check(r.shot_done(5, 1, Vector3(0, 0, -2), false), "B's report is taken first (no turn order)")
	_check(not r.can_shoot(5) and r.waiting_on() == [1] and not r.all_shot(), "B is done for the round, waiting on A")
	r.shot_done(1, 1, Vector3(0.5, 0, -1), false)
	_check(r.all_shot(), "every golfer has shot")
	r.enemy_phase()
	_check(r.phase == CombatRules.PHASE_ENEMY and r.marks.is_empty() and not r.can_shoot(1), "enemy phase: marks fire, nobody putts")
	r.next_round()
	_check(r.phase == CombatRules.PHASE_PLAYER and r.round == 2 and r.can_shoot(1) and r.can_shoot(5) and r.marks.size() == 1,
			"next round: everyone putts again, the slime marks again")


func _test_damage() -> void:
	var r := _rules(2, [_slime(Vector3(0, 0, -5))])
	r.start()
	r.shot_done(1, 1, Vector3(0.9, 0, -5.5), false)   # inside the 1.2 m zone
	r.shot_done(5, 1, Vector3(0, 0, -3.5), false)     # 1.5 m away
	r.enemy_phase()
	_check(r.player(1).hearts == 2 and r.player(5).hearts == 3, "a ball resting in the zone loses a heart, one outside does not")
	_check(r.hits.size() == 1 and r.hits[0].player == 1, "the hit is listed for the animation")
	r.next_round()
	r.shot_done(1, 2, Vector3(3, 0, -8), false, 1)
	_check(r.player(1).strokes == 3 and r.player(1).hearts == 1, "a fall costs a stroke and a heart")
	var lim := _rules(1, [], 3)
	lim.start()
	for i in 5:
		lim.shot_done(1, lim.round, Vector3(0, 0, -1), false)
		lim.enemy_phase()
		lim.next_round()
	lim.shot_done(1, lim.round, Vector3(0, 0, -1), false)
	_check(lim.player(1).picked_up and lim.player(1).strokes == 6 and lim.player(1).hearts == 2,
			"reaching the stroke limit (par + 3) picks the ball up and costs a heart")
	_check(lim.is_finished(), "solo: picked up ends the hole")
	var holed := _rules(2, [_slime(CUP + Vector3(0.5, 0, 0))])
	holed.start()
	holed.shot_done(1, 1, CUP, true)
	holed.shot_done(5, 1, Vector3(0, 0, -6), false)
	holed.enemy_phase()
	_check(holed.player(1).holed and holed.player(1).hearts == 3, "a holed ball is safe even inside a zone")


func _test_fallen_and_revive() -> void:
	var r := _rules(2, [_slime(Vector3(0, 0, -5))], 1)
	r.start()
	r.shot_done(1, 1, Vector3(0, 0, -5.5), false)
	r.shot_done(5, 1, Vector3(0, 0, -2), false)
	r.enemy_phase()
	var a := r.player(1)
	_check(a.fallen and a.hearts == 0 and a.cairn == Vector3(0, 0, -5.5), "at 0 hearts A is fallen, cairn where the ball rested")
	_check(r.hits[0].fell, "the hit says it felled them")
	r.next_round()
	_check(not r.can_shoot(1) and r.waiting_on() == [5], "a fallen golfer sits out")
	# B stops just inside the 1 m revive ring (also inside the slime's zone).
	r.shot_done(5, 2, Vector3(0.9, 0, -5.5), false)
	_check(not a.fallen and a.hearts == 1 and a.pos == a.cairn, "B's ball resting in the ring revives A with 1 heart, ball at the cairn")
	_check(a.strokes == 1 and r.player(5).strokes == 2, "the revive costs only B's stroke")
	_check(r.news[-1] == "B revived A", "news line: B revived A")
	_check(r.all_shot(), "A comes back from the next player phase")
	var far := _rules(2, [_slime(Vector3(0, 0, -5))], 1)
	far.start()
	far.shot_done(1, 1, Vector3(0, 0, -5), false)
	far.shot_done(5, 1, Vector3(0, 0, -1), false)
	far.enemy_phase()
	far.next_round()
	far.shot_done(5, 2, Vector3(0, 0, -6.1), false)
	_check(far.player(1).fallen, "a ball resting outside the ring (1.1 m) does not revive")


func _test_finish_and_marks() -> void:
	var r := _rules(2, [_slime(Vector3(5, 0, -5))], 3)
	r.player(1).hearts = 2
	r.player(5).hearts = 2
	r.start()
	r.shot_done(1, 1, CUP, true)   # hole in one: under par
	r.shot_done(5, 1, Vector3(0, 0, -6), false)
	r.enemy_phase()
	r.next_round()
	r.shot_done(5, 2, Vector3(0, 0, -8), false)
	r.enemy_phase()
	r.next_round()
	r.shot_done(5, 3, CUP, true)
	_check(r.is_finished() and not r.wiped, "everyone holed: the hole is over")
	var b := r.scoreboard()
	_check(b[0].glory and b[0].par and r.player(1).hearts == 3, "under par: Glory, +1 heart (2 -> 3)")
	_check(b[1].par and not b[1].glory and r.player(5).hearts == 2, "par: the Par mark, no extra heart")
	_check(b[0].survived and b[0].all_alive and b[1].all_alive and not b[0].untouched, "co-op: Survived and All Alive, no Untouched")
	r = _rules(2, [_slime(Vector3(0, 0, -5))], 3)
	r.player(1).hearts = 3
	r.start()
	r.shot_done(1, 1, CUP, true)
	_check(r.player(1).hearts == 3, "")
	r.shot_done(5, 1, Vector3(0, 0, -5), false)
	r.enemy_phase()
	_check(r.player(1).hearts == 3, "hearts never pass the maximum")
	var solo := _rules(1, [_slime(Vector3(0, 0, -5))], 1)
	solo.start()
	solo.shot_done(1, 1, Vector3(0, 0, -5), false)
	solo.enemy_phase()
	_check(solo.is_finished() and solo.wiped and solo.player(1).strokes == solo.stroke_limit(),
			"solo: falling wipes the party, the score is the stroke limit")
	_check(not solo.scoreboard()[0].survived, "no Survived mark after a wipe")
	var clean := _rules(1, [], 3)
	clean.start()
	clean.shot_done(1, 1, Vector3(0, 0, -5), false)
	clean.enemy_phase()
	clean.next_round()
	clean.shot_done(1, 2, CUP, true)
	_check(clean.scoreboard()[0].untouched and not clean.scoreboard()[0].all_alive, "solo without losing a heart: Untouched")
	var team := _rules(2, [_slime(Vector3(0, 0, -5))], 1)
	team.start()
	team.shot_done(1, 1, Vector3(0, 0, -5), false)
	team.shot_done(5, 1, CUP, true)
	team.enemy_phase()
	_check(team.is_finished() and not team.wiped and not team.scoreboard()[1].all_alive and team.scoreboard()[1].survived,
			"one fallen, one holed: Survived but not All Alive")


func _test_clear_either() -> void:
	var r := _rules(2, [_slime(Vector3(0, 0, -5), 1), _slime(Vector3(2, 0, -5), 2)], 3, CombatRules.Clear.EITHER)
	r.start()
	r.shot_done(1, 1, Vector3(0, 0, -4), false, 0, [1])
	_check(not r.enemy(1).alive and r.marks.size() == 1 and r.marks[0].enemy == 2, "a knocked-over enemy's mark is cancelled")
	_check(not r.is_finished(), "one enemy still standing")
	r.shot_done(5, 1, Vector3(2, 0, -4), false, 0, [2, 2])
	_check(r.is_finished() and r.player(1).cleared and r.player(5).cleared and r.player(5).strokes == 1,
			"Either: knocking over the last enemy clears the hole at current strokes")
	var h := _rules(1, [_slime(Vector3(0, 0, -5))], 3, CombatRules.Clear.HOLE_OUT)
	h.start()
	h.shot_done(1, 1, Vector3(0, 0, -4), false, 0, [1])
	_check(not h.is_finished() and h.marks.is_empty(), "Hole out: no enemies left, still have to hole out")


func _test_caster_aim() -> void:
	var caster := {"id": 3, "kind": CombatRules.CASTER, "pos": Vector3(0, 0, -8)}
	var r := _rules(2, [caster])
	r.player(1).hearts = 2
	r.start()
	_check(r.marks.size() == 1 and r.marks[0].target == 5 and r.marks[0].radius == CombatRules.CASTER_RADIUS,
			"the rune caster marks the healthiest golfer (B, 3 hearts)")
	r = _rules(2, [caster])
	r.players[1].pos = Vector3(0, 0, -6)
	r.start()
	_check(r.marks[0].target == 5 and r.marks[0].center == Vector3(0, 0, -6), "on a tie it marks the nearest ball")
	r.shot_done(5, 1, Vector3(1, 0, -6), false)   # moved out of the 0.8 m circle
	r.shot_done(1, 1, Vector3(0, 0, -1), false)
	r.enemy_phase()
	_check(r.player(5).hearts == 3, "putting out of the marked circle dodges it")


func _test_refused() -> void:
	var r := _rules(2, [])
	r.start()
	_check(not r.shot_done(1, 2, Vector3.ZERO, false), "a report for the wrong round is refused")
	r.shot_done(1, 1, Vector3(0, 0, -2), false)
	_check(not r.shot_done(1, 1, Vector3(0, 0, -4), false) and r.player(1).strokes == 1, "a second report in one round is refused")
	_check(not r.shot_done(42, 1, Vector3.ZERO, false), "a stranger's report is refused")
	_check(r.remove_player(5) and r.all_shot(), "a golfer leaving no longer holds up the round")
	r.enemy_phase()
	r.next_round()
	_check(r.waiting_on() == [1], "gone golfers are skipped from then on")


func _test_round_trip() -> void:
	var r := _rules(2, [_slime(Vector3(0, 0, -5)), {"id": 2, "kind": CombatRules.CASTER, "pos": Vector3(1, 0, -7)}])
	r.start()
	r.shot_done(1, 1, Vector3(0, 0, -4), false)
	var bytes := var_to_bytes(r.to_dict())
	var c := CombatRules.from_dict(bytes_to_var(bytes))
	_check(c.version == r.version and c.players[0].strokes == 1 and c.enemies.size() == 2 and c.marks.size() == 2
			and c.phase == r.phase and c.round == r.round and c.can_shoot(5) and not c.can_shoot(1),
			"state survives the trip through var_to_bytes")


func _test_referee() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.last_golfer_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.2
	CombatReferee.last_golfer_time = 0.3
	CombatReferee.settle_time = 0.05
	var h := HoleData.test_hole()
	var ref := CombatReferee.new()
	root.add_child(ref)
	ref.setup([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], h, [_slime(Vector3(0, 0, -3))])
	var seen: Array[String] = []
	ref.changed.connect(func(d): seen.append(d.phase))
	ref.start()
	ref.shot_done(1, 1, Vector3(0, 0, -3.2), false)
	var st := ref.state()
	_check(st.timer_id == 2 and st.timer > 0.0, "one golfer left: their timer starts (%.2f s)" % st.timer)
	ref.shot_started(2)
	_check(ref.state().timer_id == 0, "the timer stops once they hit")
	ref.shot_done(2, 1, Vector3(0, 0, -1), false)
	for i in 60:
		await process_frame
	_check(seen.has("enemy") and ref.rules.round == 2 and ref.rules.phase == CombatRules.PHASE_PLAYER,
			"after everyone shot: enemy phase, then round 2 (%s)" % [seen])
	_check(ref.rules.player(1).hearts == 2, "A rested in the slime's zone and lost a heart")
	ref.shot_done(2, 2, Vector3(0, 0, -2), false)
	var t0 := Time.get_ticks_msec()
	while ref.rules.round == 2 and Time.get_ticks_msec() - t0 < 3000:
		await process_frame
	_check(ref.rules.player(1).strokes == 2 and ref.rules.round == 3, "A ran out of time: the stroke counted, ball stayed put")
	ref.queue_free()
	var solo := CombatReferee.new()
	root.add_child(solo)
	solo.setup([{"id": 1, "name": "A"}], h, [])
	solo.start()
	_check(solo.state().timer_id == 0, "no timer in solo")
	solo.queue_free()
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.last_golfer_time = old[1]
	CombatReferee.settle_time = old[2]


func _test_placement() -> void:
	var counts: Array[int] = []
	var ok := true
	var why := ""
	for d in [1, 3, 5]:
		var h := HoleGenerator.generate(d, 7)
		if h == null:
			ok = false
			why = "no hole at %d" % d
			continue
		var list := CombatRules.place_enemies(h, 11, d)
		counts.append(list.size())
		var planner := HolePlanner.new(h)
		for e in list:
			var p: Vector3 = e.pos
			var flat := Vector2(p.x, p.z)
			if CombatRules._flat(p, h.tee) < 1.8 or CombatRules._flat(p, h.cup) < 1.8:
				ok = false
				why = "too near tee/cup"
			if absf(planner.floor_y(flat) - p.y) > 0.01:
				ok = false
				why = "not on the floor"
			for o in list:
				if o != e and CombatRules._flat(o.pos, p) < 2.5:
					ok = false
					why = "too close together"
		if list != CombatRules.place_enemies(h, 11, d):
			ok = false
			why = "not repeatable"
	_check(ok, "enemies stand on the floor, 1.8 m+ from tee and cup (zones never reach them), 2.5 m apart, same seed same spots %s" % why)
	_check(counts.size() == 3 and counts.min() >= 1 and counts[0] + counts[1] + counts[2] >= 5, "difficulty 1/3/5 get %s enemies" % [counts])
	var crypt := HoleData.load_json("res://holes/crypt_sampler.json")
	var cl := CombatRules.place_enemies(crypt, 3, 2)
	_check(cl.size() == 2 and cl[0].kind == CombatRules.SLIME and cl[1].kind == CombatRules.CASTER,
			"a hand-made hole gets a slime and a rune caster")


func _test_pictures() -> void:
	for kind in [CombatRules.SLIME, CombatRules.CASTER]:
		var tex: Array = Cutout.textures(kind)
		var img: Image = (tex[0] as ImageTexture).get_image()
		var back: Image = (tex[1] as ImageTexture).get_image()
		var w := img.get_width()
		var hgt := img.get_height()
		_check(img.get_pixel(0, 0).a < 0.1 and img.get_pixel(w / 2, hgt / 2).a > 0.9, "%s picture: clear corner, painted middle" % kind)
		_check(back.get_pixel(w / 2, hgt / 2).a > 0.9 and back.get_pixel(w / 2, hgt / 2).r > back.get_pixel(w / 2, hgt / 2).b,
				"%s back: plain cardboard" % kind)
	_check(Cutout.textures(CombatRules.SLIME) == Cutout.textures(CombatRules.SLIME), "pictures are painted once and kept")


# ---------------------------------------------------------------- real play

func _game(path: String, options: Dictionary) -> Node:
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_path = path
	game.combat_solo = true
	game.combat_options = options
	root.add_child(game)
	current_scene = game
	for i in 5:
		await physics_frame
	return game


func _wait(game: Node, cond: Callable, seconds := 15.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < seconds * 1000:
		await physics_frame
	return cond.call()


func _floor(game: Node) -> Vector3:
	return game.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)


func _test_solo_zone_and_hole() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.3
	CombatReferee.settle_time = 0.05
	# Test Hole: tee (0,0,0), cup (0,0,-6), par 2. The slime stands beside the
	# lane at z = -1.5, so its zone covers the middle there.
	var game: Node = await _game("res://holes/test_hole.json", {"enemies": [_slime(Vector3(-0.7, 0, -1.6))]})
	var cp: CombatPlay = game.combat
	_check(cp != null and game.net == null and cp.referee != null, "solo combat: a local referee, no network")
	_check(cp.cutouts.size() == 1 and cp.mark_count() == 1, "the slime stands and its zone is marked before the first putt")
	_check(game.score_text().contains("Your stroke") and game.score_text().contains(CombatPlay.hearts_text(3, 3)),
			"HUD: your stroke and three hearts")
	var glance: String = game.glance_text()
	_check(glance.contains("Your stroke") and glance.contains(CombatPlay.hearts_text(3, 3))
			and not glance.contains("Enemies standing") and game.score_text().contains("Enemies standing"),
			"at-a-glance HUD keeps the stroke and hearts, the enemy count moves to the details")
	_check(game._hud_3d.text == glance, "the label over the cup shows only the at-a-glance text")
	_check(game.help_details().contains("Enemies standing") and not game.help_details().contains("Your stroke")
			and game.controls_text().contains("R  restart the hole"),
			"the help panel lists only what the HUD left out, and R restarts a combat hole")
	var planner := HolePlanner.new(game.hole)
	var speed := planner.speed_for(Vector2(0, 0), Vector2(0, -1.6))
	_check(game.take_putt(Vector3.FORWARD, speed), "first putt")
	_check(not game.can_putt(), "no second putt while it rolls")
	await _wait(game, func(): return cp.rules.round == 2 and cp.rules.phase == CombatRules.PHASE_PLAYER)
	var rest := _floor(game)
	_check(CombatRules._flat(rest, Vector3(-0.7, 0, -1.6)) < CombatRules.SLIME_RADIUS, "the ball stopped in the zone (%s)" % rest)
	_check(cp.rules.player(1).hearts == 2, "the enemy phase took a heart")
	_check(game.score_text().contains(CombatPlay.hearts_text(2, 3)), "HUD shows two hearts")
	_check(game.can_putt(), "round 2: putt again")
	var at := _floor(game)
	var shot := planner.next_shot(at)
	game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 3.0)
	await _wait(game, func(): return cp.rules.is_finished())
	var me := cp.rules.player(1)
	_check(cp.rules.is_finished() and me.holed and me.strokes == 2, "holed in 2 (par 2): %s" % me.strokes)
	_check(game.score_text().contains("Hole cleared") and game.score_text().contains("Par") and game.score_text().contains("R: play again"),
			"HUD: cleared, the Par mark, R to play again")
	game.reset_hole()
	await process_frame
	await process_frame
	var again: Node = current_scene
	_check(again != game and again.combat != null and again.combat.rules.player(1).strokes == 0, "R plays the combat hole again from the start")
	again.queue_free()
	await process_frame
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]


func _test_knockdown() -> void:
	var game: Node = await _game("res://holes/test_hole.json", {"enemies": [_slime(Vector3(0, 0, -1.5))]})
	var cp: CombatPlay = game.combat
	var c: Cutout = cp.cutouts[1]
	game.take_putt(Vector3.FORWARD, 2.5)
	var hit := await _wait(game, func(): return c.knocked, 5.0)
	_check(hit, "the putt tipped the slime over")
	await _wait(game, func(): return game.ball.at_rest and cp.rules.player(1).strokes == 1, 10.0)
	var z: float = game.ball.global_position.z
	_check(z > -1.3, "the ball bounced back off it like a post (rests at z %.2f)" % z)
	_check(not cp.rules.enemy(1).alive and cp.rules.marks.is_empty() and cp.mark_count() == 0, "the referee counts it down and its zone is gone")
	_check(cp.rules.news.any(func(n): return n.contains("knocked over a slime")), "news line about the knockdown")
	for i in 80:
		await physics_frame
	_check(c.collision_layer == 0 and not c.get_node("Pivot/Tipper").visible, "it crumbled away: no collision, nothing left to bump")
	game.queue_free()
	await process_frame


func _test_solo_fall() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.2
	CombatReferee.settle_time = 0.05
	var game: Node = await _game("res://holes/test_hole.json", {"hearts": 1, "enemies": [_slime(Vector3(-0.7, 0, -1.6))]})
	var cp: CombatPlay = game.combat
	var planner := HolePlanner.new(game.hole)
	game.take_putt(Vector3.FORWARD, planner.speed_for(Vector2(0, 0), Vector2(0, -1.6)))
	await _wait(game, func(): return cp.rules.is_finished())
	_check(cp.rules.wiped and cp.rules.player(1).fallen, "at 1 heart the zone fells the solo golfer and the hole ends")
	_check(game.score_text().contains("You fell") and not game.ball.visible, "HUD says you fell, the ball is gone")
	game.queue_free()
	await process_frame
	# A fall during a stroke costs a heart.
	game = await _game("res://holes/test_hole.json", {"hearts": 3, "enemies": []})
	cp = game.combat
	game.take_putt(Vector3.FORWARD, 0.5)
	game.ball.fell_out.emit()   # as if it went over an edge
	await _wait(game, func(): return cp.rules.player(1).strokes > 0)
	_check(cp.rules.player(1).hearts == 2 and cp.rules.player(1).strokes == 2, "falling off costs a heart and a stroke")
	game.queue_free()
	await process_frame
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]


func _test_menu_toggle() -> void:
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var b: Button = menu.find_child("CombatButton", true, false)
	_check(b != null and b.text.contains("off"), "hole menu has a Combat toggle, off by default")
	b.pressed.emit()
	_check(menu.combat and b.text.contains("on"), "pressing it turns combat on")
	var game: Node = menu.start_game("res://holes/test_hole.json")
	await process_frame
	await process_frame
	_check(game.combat != null, "a hole started from the menu is a combat hole")
	load("res://scripts/hole_menu.gd").combat = false
	game.queue_free()
	await process_frame
