extends SceneTree
## Combat tests (combat is part of every hole):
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
	_test_combat_plan()
	_test_pictures()
	await _test_plain_hole()
	await _test_solo_zone_and_hole()
	await _test_putt_too_late()
	await _test_knockdown()
	await _test_solo_fall()
	_test_void_rules()
	await _test_stuck_ball()
	_test_sounds()
	await _test_vr_hearts()
	await _test_builder()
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
	r.shot_done(1, 1, Vector3(0.4, 0, -5.4), false)   # inside the 0.72 m zone
	r.shot_done(5, 1, Vector3(0, 0, -3.5), false)     # 1.5 m away
	r.enemy_phase()
	_check(r.player(1).hearts == 2 and r.player(5).hearts == 3, "a ball resting in the zone loses a heart, one outside does not")
	_check(r.hits.size() == 1 and r.hits[0].player == 1, "the hit is listed for the animation")
	r.next_round()
	r.shot_done(1, 2, Vector3(3, 0, -8), false, 1)
	_check(r.player(1).strokes == 3 and r.player(1).hearts == 2, "a plain fall costs a stroke and no heart")
	r.shot_done(5, 2, Vector3(3, 0, -8), false, 2, [], 1)
	_check(r.player(5).strokes == 4 and r.player(5).hearts == 2, "two falls, one into a trap: two strokes and one heart")
	# Casey: a ball that fell and was put back inside a zone is safe from it.
	var safe := _rules(1, [_slime(Vector3(0, 0, -5))])
	safe.start()
	safe.shot_done(1, 1, Vector3(0, 0, -5.3), false, 1)
	_check(safe.player(1).safe and safe.player(1).hearts == 3, "a fall makes the ball safe this round")
	safe.enemy_phase()
	_check(safe.player(1).hearts == 3 and safe.hits.size() == 1 and safe.hits[0].safe and safe.hits[0].damage == 0,
			"the zone it was put back in does not hit it again")
	safe.next_round()
	_check(not safe.player(1).safe, "the next round it can be hit again")
	safe.shot_done(1, 2, Vector3(0, 0, -5.3), false)
	safe.enemy_phase()
	_check(safe.player(1).hearts == 2, "a stroke with no fall rests in the zone and loses a heart")
	# Casey, 2026-12-26: one heart a turn at most.
	var mid := _rules(1, [_slime(Vector3(0, 0, -5)), _slime(Vector3(0.4, 0, -5)), _slime(Vector3(0.2, 0, -5.4))])
	mid.start()
	mid.shot_done(1, 1, Vector3(0.2, 0, -5.1), false)
	mid.enemy_phase()
	_check(mid.player(1).hearts == 2 and mid.player(1).lost == 1 and mid.hits.size() == 3
			and mid.hits.filter(func(h): return h.damage > 0).size() == 1, "in three zones at once: one heart, shown once")
	mid.next_round()
	mid.shot_done(1, 2, Vector3(0.2, 0, -5.1), false)
	mid.enemy_phase()
	_check(mid.player(1).hearts == 1, "staying there costs another the next round")
	mid.next_round()
	mid.player(1).hearts = 3
	mid.shot_void(1, 3, 1, [], 1)
	mid.shot_done(1, 3, Vector3(3, 0, -1), false, 2, [], 2)
	_check(mid.player(1).hearts == 2, "falling into traps again and again in one turn costs one heart")
	var both := _rules(1, [], 3)
	both.start()
	both.shot_done(1, 1, Vector3(0, 0, -1), false, 5, [], 1)
	_check(both.player(1).picked_up and both.player(1).hearts == 2, "a trap and the stroke limit in one turn cost one heart")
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
	# B stops just inside the 0.6 m revive ring (also inside the slime's zone).
	r.shot_done(5, 2, Vector3(0.5, 0, -5.5), false)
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
	far.shot_done(5, 2, Vector3(0, 0, -5.7), false)
	_check(far.player(1).fallen, "a ball resting outside the ring (0.7 m) does not revive")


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
	ref.setup([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], h, 3, [_slime(Vector3(0, 0, -3))])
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
	ref.shot_done(2, 3, Vector3(0, 0, -2.5), false)
	ref.shot_started(1, 2)
	_check(ref.state().timer_id == 1, "a putt from the round before (it crossed with the end of A's time) doesn't stop A's timer")
	ref.shot_started(1, 3)
	_check(ref.state().timer_id == 0, "this round's putt does")
	ref.queue_free()
	var solo := CombatReferee.new()
	root.add_child(solo)
	solo.setup([{"id": 1, "name": "A"}], h, 3, [])
	solo.start()
	_check(solo.state().timer_id == 0, "no timer in solo")
	solo.queue_free()
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.last_golfer_time = old[1]
	CombatReferee.settle_time = old[2]


# ---------------------------------------------------------------- holes hold enemies

const KINDS3 := [CombatRules.SLIME, CombatRules.CASTER, CombatRules.SLIME]


func _no_enemies(h: HoleData) -> HoleData:
	h.objects = h.objects.filter(func(o): return not o.type in HoleBuilder.ENEMY_TYPES)
	return h


func _test_placement() -> void:
	var counts: Array[int] = []
	var ok := true
	var why := ""
	# Hand-made holes (generating holes here took seconds; test_generator
	# covers generated ones).
	for path in ["res://holes/crypt_sampler.json", "res://holes/v_room.json"]:
		var h := _no_enemies(HoleData.load_json(path))
		var list := CombatRules.place_enemies(h, 11, KINDS3)
		counts.append(list.size())
		var planner := HolePlanner.new(h)
		for e in list:
			var p: Vector3 = e.pos
			if CombatRules._flat(p, h.tee) < 1.8 or CombatRules._flat(p, h.cup) < 1.8:
				ok = false
				why = "too near tee/cup"
			if absf(planner.floor_y(Vector2(p.x, p.z)) - p.y) > 0.01:
				ok = false
				why = "not on the floor"
			if int(e.r) % 15 != 0:
				ok = false
				why = "facing not in 15 degree steps"
			for o in list:
				if o != e and CombatRules._flat(o.pos, p) < 2.5:
					ok = false
					why = "too close together"
		if list != CombatRules.place_enemies(h, 11, KINDS3):
			ok = false
			why = "not repeatable"
	_check(ok, "placed enemies stand on the floor, 1.8 m+ from tee and cup, 2.5 m apart, facing in 15 degree steps, same seed same spots %s" % why)
	_check(counts.size() == 2 and counts.min() >= 1 and counts[0] + counts[1] >= 3, "Crypt Sampler and The V take %s of 3 enemies" % [counts])
	# As hole objects: saved with the hole, read back to the same spots.
	var crypt := HoleData.load_json("res://holes/crypt_sampler.json")
	var placed := CombatRules.place_enemies(crypt, 3, [CombatRules.SLIME, CombatRules.CASTER])
	for e in placed:
		crypt.objects.append(CombatRules.enemy_object(e))
	var back := HoleData.from_json(crypt.to_json())
	var found := CombatRules.enemies_from_hole(back)
	var same := found.size() == 2
	for i in mini(found.size(), placed.size()):
		same = same and (found[i].pos as Vector3).distance_to(placed[i].pos) < 0.01 and found[i].r == placed[i].r \
				and found[i].kind == placed[i].kind and back.objects[found[i].id].type == found[i].kind
	_check(same, "enemies are hole objects: saved, loaded, same kind, spot and facing; id = object index")
	_check(back.clear == "hole_out", "a hole is cleared by holing out unless it says otherwise")
	back.clear = "either"
	var again := HoleData.from_json(back.to_json())
	_check(again.clear == "either" and CombatRules.clear_from_hole(again) == CombatRules.Clear.EITHER and HoleData.VERSION >= 4,
			"the clear condition is saved with the hole (format v4)")
	var planner2 := HolePlanner.new(back)
	var e0: Vector3 = found[0].pos
	_check(not planner2.clear(Vector2(e0.x, e0.z)), "the planner treats a cutout as an obstacle (putts go round it)")


## The generator's enemy plan by campaign progress (the real generated
## holes are checked in test_generator).
func _test_combat_plan() -> void:
	var rng := RandomNumberGenerator.new()
	var none := [0, 0]
	var focus := [0, 0]
	var casters := [0, 0]
	for k in 2:
		rng.seed = 99
		for i in 400:
			var plan := HoleGenerator.combat_plan(0.0 if k == 0 else 1.0, rng)
			if plan.kinds.is_empty():
				none[k] += 1
			if plan.focus:
				focus[k] += 1
			if CombatRules.CASTER in plan.kinds:
				casters[k] += 1
	_check(none[0] > 200 and none[1] < 80, "early in the campaign most holes have no enemies, late most do (%d vs %d of 400)" % none)
	_check(focus[0] == 0 and focus[1] > 60, "combat-focused holes only come later (%d late)" % focus[1])
	_check(casters[0] == 0 and casters[1] > 40, "rune casters join later (%d late)" % casters[1])


func _test_pictures() -> void:
	for kind in [CombatRules.SLIME, CombatRules.CASTER]:
		var tex: Array = Cutout.textures(kind)
		var img: Image = Cutout.pixels(tex[0])
		var back: Image = Cutout.pixels(tex[1])
		var mid := back.get_pixel(back.get_width() / 2, back.get_height() / 2)
		var w := img.get_width()
		var hgt := img.get_height()
		_check(img.get_pixel(0, 0).a < 0.1 and img.get_pixel(w / 2, hgt / 2).a > 0.9, "%s picture: clear corner, painted middle" % kind)
		_check(mid.a > 0.9 and mid.r > mid.b,
				"%s back: plain card or wood" % kind)
	_check(Cutout.textures(CombatRules.SLIME) == Cutout.textures(CombatRules.SLIME), "pictures are made once and kept")


# ---------------------------------------------------------------- real play

## Test Hole (tee (0,0,0), cup (0,0,-6), par 2) with enemies at [kind, pos, r].
func _hole(enemies: Array) -> HoleData:
	var h := HoleData.load_json("res://holes/test_hole.json")
	for e in enemies:
		h.objects.append(CombatRules.enemy_object({"kind": e[0], "pos": e[1], "r": e[2]}))
	return h


func _game(h: HoleData, options := {}) -> Node:
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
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


func _test_plain_hole() -> void:
	var game: Node = await _game(HoleData.load_json("res://holes/test_hole.json"))
	var cp: CombatPlay = game.combat
	_check(cp != null and cp.referee != null and cp.rules.enemies.is_empty(), "every hole has the rules and hearts, even with no enemies")
	_check(game.glance_text().contains(CombatPlay.hearts_text(3, 3)) and game.glance_text().split("\n").size() == 1,
			"the HUD line shows the hearts")
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.54))
	await _wait(game, func(): return game.ball.at_rest)
	_check(game.can_putt() and cp.rules.round == 2 and cp.mark_count() == 0, "no enemies: the next putt is ready the moment the ball stops")
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.05))
	await _wait(game, func(): return game.ball.at_rest)
	_check(game.strokes == 2 and cp.rules.player(1).strokes == 2, "strokes counted the same by the game and the rules")
	for i in 3:
		await _wait(game, func(): return game.can_putt(), 3.0)
		game.take_putt(Vector3.BACK, BallPhysics.speed_for_distance(0.02))
		await _wait(game, func(): return game.ball.at_rest)
	var me := cp.rules.player(1)
	_check(me.picked_up and me.hearts == 2 and not game.can_putt(), "stroking out (par + 3) picks the ball up and costs a heart")
	_check(game.glance_text().contains("stroke limit"), "the HUD says why")
	game.reset_hole()
	await physics_frame
	_check(game.can_putt() and cp.rules.player(1).hearts == 3 and game.strokes == 0, "R starts the hole over in place: hearts full, no strokes")
	game.queue_free()
	await process_frame
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	_check(menu.find_child("CombatButton", true, false) == null, "no Combat switch in the hole menu: enemies come with the hole")
	menu.queue_free()
	await process_frame


## Time runs out just as we putt (in co-op the two cross on the way): the
## round goes on, and we can putt again instead of waiting for good.
func _test_putt_too_late() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.05
	CombatReferee.settle_time = 0.02
	var game: Node = await _game(_hole([[CombatRules.SLIME, Vector3(-0.7, 0, -1.6), 0]]))
	var cp: CombatPlay = game.combat
	var from := _floor(game)
	game.take_putt(Vector3.FORWARD, 3.0)
	(cp.cutouts.values()[0] as Cutout).knocked = true   # tipped by the putt that won't count
	cp.referee.rules.time_out(1)
	cp.referee._after_change()
	await _wait(game, func(): return cp.rules.round == 2 and cp.rules.phase == CombatRules.PHASE_PLAYER)
	for i in 5:
		await physics_frame
	_check(cp.rules.round == 2 and game.can_putt() and not cp.is_shooting(), "out of time while the ball rolled: round 2, and we can putt")
	_check(_floor(game).distance_to(from) < 0.05 and cp.rules.player(1).strokes == 1 and game.strokes == 1,
			"the ball is back where it was hit from, one stroke counted")
	_check(not (cp.cutouts.values()[0] as Cutout).knocked, "and the enemy that putt tipped stands again, as the referee has it")
	game.queue_free()
	await process_frame
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]


func _test_solo_zone_and_hole() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.3
	CombatReferee.settle_time = 0.05
	# The slime stands beside the lane at z = -1.6, so its zone covers the middle there.
	CombatSound.played.clear()
	var game: Node = await _game(_hole([[CombatRules.SLIME, Vector3(-0.7, 0, -1.6), 0]]))
	var cp: CombatPlay = game.combat
	_check(CombatSound.played == ["mark"], "a sound cue when the slime marks its zone")
	_check(cp != null and cp.session == null and cp.referee != null, "solo: a local referee, no network")
	_check(cp.cutouts.size() == 1 and cp.cutouts.has(game.hole.objects.size() - 1) and cp.mark_count() == 1,
			"the hole's slime was built with the hole (id = its object index) and its zone is marked before the first putt")
	_check(game.glance_text().contains(CombatPlay.hearts_text(3, 3)) and not game.glance_text().contains("Enemies standing")
			and game.score_text().contains("Enemies standing"), "HUD: hearts at a glance, the enemy count in the details")
	_check(game.hud_info().lines.is_empty() and game.hud_info().clear_kind == "hole_out", "the card: no status lines, says hole out clears it")
	# The zone hugs the floor and stops at the lane's rail (Casey).
	var m: Dictionary = cp.rules.marks[0]
	var reach: Array = m.reach
	var west := CombatRules.reach_at(reach, PI)
	var east := CombatRules.reach_at(reach, 0.0)
	_check(reach.size() == CombatRules.ZONE_SPOKES and west < 0.35 and east > CombatRules.SLIME_RADIUS - 0.01,
			"the slime's zone stops at the rail beside it (%.2f m that way, %.2f m the open way)" % [west, east])
	_check(not CombatRules.inside(m.center, m.radius, reach, Vector3(-1.25, 0, -1.6))
			and CombatRules.inside(m.center, m.radius, reach, Vector3(-0.2, 0, -1.6)),
			"so a spot past the rail is not in it, the open lane is")
	var fill: MeshInstance3D = cp._marks_root.get_child(0).get_node("Fill")
	var top := -INF
	for v in (fill.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		top = maxf(top, v.y)
	_check(top < 0.03, "the zone lies on the floor (highest point %.3f m up)" % top)
	_check(game.controls_text().contains("R  restart the hole"), "R restarts the hole")
	var planner := HolePlanner.new(HoleData.load_json("res://holes/test_hole.json"))
	var speed := planner.speed_for(Vector2(0, 0), Vector2(0, -1.6))
	_check(game.take_putt(Vector3.FORWARD, speed), "first putt")
	_check(not game.can_putt(), "no second putt while it rolls")
	await _wait(game, func(): return cp.rules.round == 2 and cp.rules.phase == CombatRules.PHASE_PLAYER)
	var rest := _floor(game)
	_check(CombatRules._flat(rest, Vector3(-0.7, 0, -1.6)) < CombatRules.SLIME_RADIUS, "the ball stopped in the zone (%s)" % rest)
	_check(cp.rules.player(1).hearts == 2, "the enemy phase took a heart")
	_check(CombatSound.played.slice(-2) == ["hit", "mark"], "a hit cue in the enemy phase, then the next round's mark (%s)" % [CombatSound.played])
	_check(game.glance_text().contains(CombatPlay.hearts_text(2, 3)), "HUD shows two hearts")
	_check(game.can_putt(), "round 2: putt again")
	var at := _floor(game)
	var shot := planner.next_shot(at)
	game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 3.0)
	await _wait(game, func(): return cp.rules.is_finished())
	var me := cp.rules.player(1)
	_check(cp.rules.is_finished() and me.holed and me.strokes == 2, "holed in 2 (par 2): %s" % me.strokes)
	_check(game.score_text().contains("Hole cleared") and game.score_text().contains("Par") and game.hud_card.plain_text().contains("R: play again"),
			"cleared, the Par mark, R to play again")
	game.queue_free()
	await process_frame
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]


## Cutouts are fixed boards facing the way they were turned (Casey): a ball
## hitting a square-on one comes straight back, an angled one sends it off
## to the side like a rail would.
func _test_knockdown() -> void:
	var game: Node = await _game(_hole([[CombatRules.SLIME, Vector3(0, 0, -1.5), 0]]))
	var cp: CombatPlay = game.combat
	var c: Cutout = cp.cutouts.values()[0]
	var face := c.facing()
	_check(face.distance_to(Vector3(0, 0, 1)) < 0.01, "r 0: the picture faces south, towards the tee")
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(2.79))
	var hit := await _wait(game, func(): return c.knocked, 5.0)
	_check(hit, "the putt tipped the slime over")
	_check(CombatSound.last_played == "knock", "with a wooden knock")
	_check(await _wait(game, func(): return CombatSound.played.has("topple"), 1.0), "and a clatter as it lands")
	await _wait(game, func(): return game.ball.at_rest and cp.rules.player(1).strokes == 1, 10.0)
	var p: Vector3 = game.ball.global_position
	_check(p.z > -1.3 and absf(p.x) < 0.1, "square on, the ball bounced straight back (rests at %s)" % p)
	_check(not cp.rules.enemy(c.enemy_id).alive and cp.rules.marks.is_empty() and cp.mark_count() == 0, "the referee counts it down and its zone is gone")
	_check(cp.rules.news.any(func(n): return n.contains("knocked over a slime")), "news line about the knockdown")
	for i in 80:
		await physics_frame
	_check(c.collision_layer == 0 and not c.get_node("Pivot/Tipper").visible, "it crumbled away: no collision, nothing left to bump")
	game.reset_hole()
	await physics_frame
	_check(not c.knocked and c.collision_layer == 1 and c.get_node("Pivot/Tipper").visible and cp.rules.enemy(c.enemy_id).alive,
			"R puts it back on its stand")
	game.queue_free()
	await process_frame
	# Turned 45 degrees: the same putt glances off to the side.
	game = await _game(_hole([[CombatRules.SLIME, Vector3(0, 0, -1.5), 45]]))
	cp = game.combat
	c = cp.cutouts.values()[0]
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(2.5))
	var t0 := Time.get_ticks_msec()
	var side := 0.0
	while Time.get_ticks_msec() - t0 < 3000 and game.ball.global_position.z > -1.45:
		await physics_frame
	for i in 6:
		await physics_frame
	var v: Vector3 = game.ball.linear_velocity
	_check(c.knocked and absf(v.x) > absf(v.z) and absf(v.x) > 0.5,
			"turned 45 degrees, the board sends the ball off sideways (velocity %s)" % v)
	game.queue_free()
	await process_frame


func _test_solo_fall() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.2
	CombatReferee.settle_time = 0.05
	var game: Node = await _game(_hole([[CombatRules.SLIME, Vector3(-0.7, 0, -1.6), 0]]), {"hearts": 1})
	var cp: CombatPlay = game.combat
	var planner := HolePlanner.new(HoleData.load_json("res://holes/test_hole.json"))
	game.take_putt(Vector3.FORWARD, planner.speed_for(Vector2(0, 0), Vector2(0, -1.6)))
	await _wait(game, func(): return cp.rules.is_finished())
	_check(cp.rules.wiped and cp.rules.player(1).fallen, "at 1 heart the zone fells a solo golfer and the hole ends")
	_check(game.glance_text().contains("You fell") and not game.ball.visible, "HUD says you fell, the ball is gone")
	game.reset_hole()
	await physics_frame
	_check(game.ball.visible and game.can_putt() and cp.rules.player(1).hearts == 1, "R: back on the tee to try again")
	game.queue_free()
	await process_frame
	# A plain fall during a stroke costs no heart (Casey, 2026-12-26); one into a trap does.
	game = await _game(HoleData.load_json("res://holes/test_hole.json"))
	cp = game.combat
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.14))
	game.ball.fell_out.emit()   # as if it went over an edge
	await _wait(game, func(): return cp.rules.player(1).strokes > 0)
	_check(cp.rules.player(1).hearts == 3 and cp.rules.player(1).strokes == 2, "falling off costs a stroke and no heart")
	await _wait(game, func(): return game.can_putt())
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.14))
	game.ball.fell_in_trap = true
	game.ball.fell_out.emit()
	await _wait(game, func(): return cp.rules.player(1).strokes > 2)
	_check(cp.rules.player(1).hearts == 2 and cp.rules.player(1).strokes == 4, "falling into a trap costs a heart and a stroke")
	game.queue_free()
	await process_frame
	# Fell, came back inside a zone: no heart in the enemy phase.
	game = await _game(_hole([[CombatRules.SLIME, Vector3(-0.7, 0, -1.6), 0]]))
	cp = game.combat
	game.take_putt(Vector3.FORWARD, planner.speed_for(Vector2(0, 0), Vector2(0, -1.6)))
	game.ball.fell_out.emit()   # as if it fell and was put back where it now rests
	await _wait(game, func(): return cp.rules.round == 2)
	_check(cp.rules.player(1).hearts == 3 and cp.rules.hits.is_empty() and game.can_putt(),
			"a ball that fell and rests in a zone keeps its hearts (%d hearts)" % cp.rules.player(1).hearts)
	game.queue_free()
	await process_frame
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]


## A stuck ball's stroke is void: no stroke, shoot again this round; enemies
## it knocked stay down and a fall on the way still costs.
func _test_void_rules() -> void:
	var r := _rules(2, [_slime(Vector3(0, 0, -5))])
	r.start()
	_check(r.shot_void(1, 1, 0, [1]) and r.player(1).strokes == 0 and r.can_shoot(1),
			"a void stroke costs nothing and the golfer shoots again this round")
	_check(not r.enemy(1).alive, "an enemy the stuck ball knocked over stays down")
	_check(not r.all_shot() and r.waiting_on().has(1), "the round still waits for that golfer")
	r.shot_void(5, 1, 1)
	_check(r.player(5).strokes == 1 and r.player(5).hearts == 3 and r.can_shoot(5), "a fall during a void stroke still costs a stroke")
	r.shot_void(5, 1, 1, [], 1)
	_check(r.player(5).strokes == 2 and r.player(5).hearts == 2 and r.can_shoot(5), "and one into a trap a heart too")
	_check(not r.shot_void(1, 2), "a void report for another round is refused")


## A ball that cannot settle (wedged, creeping along a rail) goes back where
## it was hit from after BallPhysics.STUCK_TIME and the stroke is refunded
## (Casey, 2026-12-13). A ball a moving part woke goes back where it lay.
func _test_stuck_ball() -> void:
	var game: Node = await _game(HoleData.load_json("res://holes/test_hole.json"))
	var cp: CombatPlay = game.combat
	var ball: GolfBall = game.ball
	var tee: Vector3 = ball.global_position
	var stuck := [0]
	ball.got_stuck.connect(func(): stuck[0] += 1)
	game.take_putt(Vector3.FORWARD, 1.0)
	_check(game.strokes == 1, "the putt counts at first")
	for i in 20:
		await physics_frame
	var spot := ball.global_position
	# Hold it creeping on one spot, as when wedged between a slope and a rail.
	var t := 0.0
	while stuck[0] == 0 and t < BallPhysics.STUCK_TIME + 2.0:
		ball.global_position = spot + Vector3(0.002 * sin(t * 20.0), 0, 0)
		ball.linear_velocity = Vector3(0.08, 0, 0)
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	_check(stuck[0] == 1 and absf(t - BallPhysics.STUCK_TIME) < 0.3, "a ball that cannot settle counts as stuck after %.1f s (took %.2f s)" % [BallPhysics.STUCK_TIME, t])
	for i in 5:
		await physics_frame
	_check(ball.at_rest and ball.global_position.distance_to(tee) < 0.01, "it is back where it was hit from")
	_check(game.strokes == 0 and cp.rules.player(1).strokes == 0, "and the stroke is refunded (HUD %d, rules %d)" % [game.strokes, cp.rules.player(1).strokes])
	_check(game.can_putt() and cp.rules.round == 1, "the golfer putts again in the same round")
	_check(game.take_putt(Vector3.FORWARD, 0.6) and game.strokes == 1, "and the next putt counts as stroke 1")
	await _wait(game, func(): return cp.rules.player(1).strokes > 0)
	_check(cp.rules.player(1).strokes == 1 and stuck[0] == 1, "that stroke is reported as usual")
	await _wait(game, func(): return game.can_putt())
	# Woken by a moving part (not a putt): back where it lay, no refund.
	var lay := ball.global_position
	ball.wake()
	t = 0.0
	while not ball.at_rest and t < BallPhysics.STUCK_TIME + 2.0:
		ball.global_position = lay + Vector3(0.05, 0, 0)
		ball.linear_velocity = Vector3(0.08, 0, 0)
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	for i in 5:
		await physics_frame
	_check(ball.at_rest and ball.global_position.distance_to(lay) < 0.01 and stuck[0] == 1 and game.strokes == 1,
			"a stuck ball a moving part woke goes back where it lay, with no refund")
	game.queue_free()
	await process_frame


## The hole builder: enemies on the Objects palette, turned in 15 degree
## steps, and the clear condition on the Hole page.
func _test_builder() -> void:
	_check(HoleEdit.OBJECTS.has("slime") and HoleEdit.OBJECTS.has("caster"), "slime and rune caster are builder objects")
	var edit := HoleEdit.new(HoleData.load_json("res://holes/test_hole.json"))
	var i := edit.place_object("caster", Vector2(0.4, -2.0), 30, true)
	_check(i >= 0 and edit.hole.objects[i].type == "caster" and int(edit.hole.objects[i].r) == 30, "a caster placed turned 30 degrees")
	var root3 := Node3D.new()
	root.add_child(root3)
	var built := HoleBuilder.build(edit.hole, root3, HoleTheme.get_theme("dungeon"))
	var c: Cutout = built.enemies.get(i)
	await process_frame
	_check(c != null and c.facing().distance_to(Vector3(sin(deg_to_rad(30)), 0, cos(deg_to_rad(30)))) < 0.01,
			"HoleBuilder builds it as a cutout facing that way")
	root3.queue_free()
	edit.set_clear("either")
	_check(edit.hole.clear == "either", "Hole page: clear by holing out or knocking every enemy over")
	edit.undo()
	_check(edit.hole.clear == "hole_out", "and undo")


## Every take of every cue is there, short enough not to run into the next.
func _test_sounds() -> void:
	for which in CombatSound.NAMES:
		var most := 7.0 if which in CombatSound.BOSS else 2.7
		for i in int(CombatSound.TAKES.get(which, 1)):
			var st := CombatSound.stream(which, i)
			var file := "_%s.wav" % which if not CombatSound.TAKES.has(which) else "_%s_%d.wav" % [which, i + 1]
			_check(st != null and st.resource_path.ends_with(file) and st.get_length() > 0.2 and st.get_length() < most,
					"%s cue, take %d (%.1f s)" % [which, i + 1, st.get_length() if st else 0.0])
	_check(CombatSound.stream("hit") == CombatSound.stream("hit"), "cues are loaded once and kept")


## VR: the hearts sit on the club shaft (design doc), kept up to date.
func _test_vr_hearts() -> void:
	var game: Node = await _game(_hole([[CombatRules.SLIME, Vector3(-0.7, 0, -1.6), 0]]))
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = game
	game.add_child(vr)
	await physics_frame
	game.player = vr
	game.reset_hole()   # a fresh state reaches the player
	await physics_frame
	var label: Label3D = vr.shaft_hearts
	_check(label != null and label.get_parent() == vr.putter and label.text == CombatPlay.hearts_text(3, 3),
			"VR: three hearts on the club shaft (%s)" % (label.text if label else "none"))
	game.queue_free()
	await process_frame
