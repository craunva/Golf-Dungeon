extends SceneTree
## Chapter 2 boss fight, step 1 (EagleFight, the Wind-Eagle's wind):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_eagle.gd
## The wind he sets each round (across, round the eye, out from the gate,
## calm once he is freed), that it holds through the golfers' turn, starts
## over after a wipe, is the same on a co-op copy, and turns the real lanes
## of the test arena in play.

var failures := 0

const GATE := Vector3(0, 0, -20)
const EYE := Vector2(0, -10)
const C1 := Vector3(-7, 0, -10)
const C2 := Vector3(0, 0, -10)
const C3 := Vector3(0, 0, -18)
const LAST := Vector3(7, 0, -10)
const S1 := Vector3(-6, 0, -10.6)
const S2 := Vector3(1, 0, -10.6)
const S3 := Vector3(1, 0, -18)
const SAFE := Vector3(0, 0, -3)
# A pinwheel: each lane lies along one side of the eye. The east lane is the
# strong one.
const LANES := [
	{"c": Vector2(2, -13), "ax": Vector2(1, 0), "accel": 1.0},
	{"c": Vector2(3, -8), "ax": Vector2(0, 1), "accel": 1.5},
	{"c": Vector2(-2, -7), "ax": Vector2(-1, 0), "accel": 1.0},
	{"c": Vector2(-3, -12), "ax": Vector2(0, -1), "accel": 1.0},
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_schedule()
	_test_holds_and_restarts()
	_test_copy_and_hard()
	_test_field()
	await _test_live()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _fight(entries: Array, hearts := 3) -> EagleFight:
	var r := EagleFight.new()
	var enemies := [
		{"id": 10, "kind": CombatRules.SHIELD, "pos": Vector3(-5, 0, -9), "r": 0},
		{"id": 11, "kind": CombatRules.CASTER, "pos": Vector3(6, 0, -11), "r": 0},
		{"id": 12, "kind": CombatRules.RUNE_STONE, "pos": Vector3(-3, 0, -17), "r": 0}]
	r.setup(entries, Vector3.ZERO, C1, 0, enemies, hearts, CombatRules.Clear.BOSS)
	r.setup_boss({"at": GATE, "r": 0, "arena": 20.0, "cups": {1: C1, 2: C2, 3: C3}, "lane_cup": LAST,
			"steps": {1: S1, 2: S2, 3: S3}, "guards": {10: 1, 11: 2, 12: 3}, "need": {},
			"blockers": [], "rings": [], "item_stage": {},
			"eagle": {"lanes": LANES.duplicate(true), "eye": EYE}})
	r.start()
	return r


func _next(r: BossFight) -> void:
	r.enemy_phase()
	r.next_round()


## Knock the phase's guard, then hole its cup: a hit, and on to the round after.
func _hit(r: EagleFight, guard: int, cup: Vector3) -> void:
	r.shot_done(1, r.round, SAFE, false, 0, [guard])
	_next(r)
	r.shot_done(1, r.round, cup, true)
	_next(r)


func _dirs(r: EagleFight) -> Array:
	return r.wind_now().map(func(w): return (w.dir as Vector2).snapped(Vector2(0.001, 0.001)))


func _accels(r: EagleFight) -> Array:
	return r.wind_now().map(func(w): return snappedf(float(w.accel), 0.001))


## Which way a wind turns round the eye: +1 or -1 for each lane.
func _turns(r: EagleFight) -> Array:
	var out := []
	var now := r.wind_now()
	for i in LANES.size():
		var radial: Vector2 = (LANES[i].c as Vector2) - EYE
		out.append(signf(radial.cross(now[i].dir)))
	return out


func _test_schedule() -> void:
	var r := _fight([{"id": 1, "name": "A", "hearts": 9, "max_hearts": 9}])
	var east := Vector2(1, 0)
	_check(r.wind_kind() == EagleFight.ACROSS and _dirs(r) == [east, east, east, east] and _accels(r) == [1.0, 1.5, 1.0, 1.0],
			"phase 1, round 1: every lane blows across the field (to the eagle's left), each at its own strength")
	r.shot_done(1, r.round, SAFE, false)
	_next(r)
	_check(_dirs(r) == [-east, -east, -east, -east], "round 2: the wind blows back the other way")
	_next(r)
	_check(_dirs(r) == [east, east, east, east], "round 3: and back again")
	_check(r.boss_mark().is_empty() and r.marks.all(func(m): return int(m.get("enemy", 0)) != BossFight.BOSS_ID),
			"he marks no attack yet (the doc's build step 2)")
	_hit(r, 10, C1)
	_check(r.stage == 2 and r.stage_round == 1 and r.wind_kind() == EagleFight.ROUND, "the first hit: phase 2, the wind blows round")
	var first := _turns(r)
	_check(first.min() == first.max() and absf(first[0]) == 1.0, "round the eye in a ring: every lane turns the same way %s" % [first])
	var along := true
	var now := r.wind_now()
	for i in LANES.size():
		along = along and absf((now[i].dir as Vector2).dot(LANES[i].ax)) > 0.999
	_check(along, "each lane's wind runs along the lane itself")
	_next(r)
	_check(_turns(r) == first, "round 2: the ring still turns the same way")
	_next(r)
	_check(_turns(r)[0] == -first[0] and _turns(r).min() == _turns(r).max(), "round 3: the ring reverses")
	_next(r)
	_next(r)
	_check(_turns(r) == first, "round 5: and turns back")
	_hit(r, 11, C2)
	var south := Vector2(0, 1)
	_check(r.stage == 3 and r.wind_kind() == EagleFight.OUT and _dirs(r) == [south, south, south, south]
			and _accels(r) == [1.0, 1.5, 1.0, 1.0],
			"the second hit: phase 3, every lane blows out from the gate, at its own strength at first")
	_next(r)
	var grown := r.wind_now()
	_check(is_equal_approx(float(grown[0].accel), 1.15) and is_equal_approx(float(grown[1].accel), 1.725),
			"the storm grows each round %s" % [_accels(r)])
	for i in 12:
		_next(r)
	_check(_accels(r) == [2.0, 3.0, 2.0, 2.0] and _dirs(r) == [south, south, south, south],
			"up to double, and no further %s" % [_accels(r)])
	r.shot_done(1, r.round, SAFE, false, 0, [12])
	_next(r)
	r.shot_done(1, r.round, C3, true)
	_check(r.defeated and r.stage == BossFight.LANE and not r.is_finished() and r.wind_kind() == EagleFight.CALM
			and _accels(r) == [0.0, 0.0, 0.0, 0.0], "the third hit frees him: the wind falls still at once for the last cup")
	_check(r.news.any(func(n): return String(n).contains("Wind-Eagle")) and not r.news.any(func(n): return String(n).contains("Mound-King")),
			"the news names the Wind-Eagle, not the Mound-King")
	_next(r)
	r.shot_done(1, r.round, LAST, true)
	_check(r.is_finished() and _accels(r) == [0.0, 0.0, 0.0, 0.0], "the last cup ends the hole in the calm")


func _test_holds_and_restarts() -> void:
	var r := _fight([{"id": 1, "name": "A", "hearts": 1}, {"id": 2, "name": "B", "hearts": 1}])
	_next(r)
	var before := r.wind_now()
	r.shot_done(1, r.round, SAFE, false)
	_check(r.wind_now() == before, "the wind holds while the golfers putt")
	r.shot_done(2, r.round, SAFE + Vector3(1, 0, 0), false)
	r.enemy_phase()
	_check(r.wind_now() == before, "and through the enemies' turn")
	r.next_round()
	_check(r.wind_now() != before, "it turns when the next round begins")
	# Both fall off the edge with their last heart: the fight starts over.
	r.shot_done(1, r.round, r.player(1).pos, false, 1)
	r.shot_done(2, r.round, r.player(2).pos, false, 1)
	r.enemy_phase()
	r.next_round()
	_check(r.restarts == 1 and r.stage == 1 and r.stage_round == 1 and _dirs(r)[0] == Vector2(1, 0),
			"a wipe starts the fight over, and the wind with it")
	_check(r.news.any(func(n): return String(n).contains("the wind howls")), "the wipe's news is the eagle's own")


func _test_copy_and_hard() -> void:
	var r := _fight([{"id": 1, "name": "A", "hearts": 9, "max_hearts": 9}])
	_hit(r, 10, C1)
	_next(r)
	_next(r)
	var back := CombatRules.from_dict(r.to_dict())
	_check(back is EagleFight and (back as EagleFight).stage == 2 and (back as EagleFight).wind_now() == r.wind_now(),
			"the co-op copy is an EagleFight with the same wind in every lane")
	var king := BossFight.new()
	king.setup([{"id": 1, "name": "A"}], Vector3.ZERO, C1, 0, [], 3, CombatRules.Clear.BOSS)
	king.setup_boss({"at": GATE, "cups": {1: C1, 2: C2, 3: C3}, "steps": {1: S1, 2: S2, 3: S3}})
	var kcopy := CombatRules.from_dict(king.to_dict())
	_check(kcopy is BossFight and not kcopy is EagleFight and not king.boss_mark().is_empty() and king.boss_title() == "Mound-King",
			"the Mound-King's fight is still a plain BossFight with his sword sweep")
	var hard := _fight([{"id": 1, "name": "A", "hearts": 1, "max_hearts": 1}], 1)
	_check(is_equal_approx(hard.storm_start, EagleFight.HARD_STORM), "on Hard the storm starts a third stronger")
	hard.stage = 3
	hard.stage_round = 1
	_check(is_equal_approx(float(hard.wind_now()[0].accel), 4.0 / 3.0), "phase 3, round 1 on Hard: %.2f" % float(hard.wind_now()[0].accel))
	hard.stage_round = 20
	_check(is_equal_approx(float(hard.wind_now()[0].accel), 2.0), "and still tops out at double")
	hard.stage = 1
	_check(is_equal_approx(float(hard.wind_now()[0].accel), 1.0), "phases 1 and 2 are no stronger on Hard")
	var hcopy := CombatRules.from_dict(hard.to_dict()) as EagleFight
	_check(hcopy != null and is_equal_approx(hcopy.storm_start, EagleFight.HARD_STORM), "the copy keeps the storm's start")


## The plan from a hole, and the wind laid on a real WindField.
func _test_field() -> void:
	var h := HoleData.new()
	h.clear = "boss"
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -6, -1):
		for x in range(-2, 3):
			h.add_tile("plaza", x, 0, z)
	h.add_object("boss", 0, 0, -5, 0, {"kind": EagleFight.KIND})
	h.add_object(WindField.TYPE, 1, 0, -4, 270, {"size": [2.0, 4.0], "horn": false})
	h.add_object(WindField.TYPE, -1, 0, -2, 90, {"size": [2.0, 4.0], "horn": false, "strength": 1.5})
	for i in 3:
		h.add_object("cup", -2 + i * 2, 0, -3, 0, {"stage": i + 1})
		h.add_object("rune_step", -2 + i * 2, 0, -2, 0, {"stage": i + 1})
	h.refresh()
	_check(EagleFight.is_eagle(h), "a boss hole whose boss is the eagle's kind is his")
	var plain := HoleData.new()
	plain.clear = "boss"
	plain.add_object("boss", 0, 0, -5, 0, {})
	_check(not EagleFight.is_eagle(plain), "a boss hole without the kind is not")
	var plan := EagleFight.eagle_plan(h)
	var lanes: Array = plan.eagle.lanes
	_check(lanes.size() == 2 and (plan.eagle.eye as Vector2).is_equal_approx(Vector2(0, -6))
			and is_equal_approx(float(lanes[1].accel), 1.5),
			"his plan holds the hole's lanes, their strengths and the eye between them")
	var r := EagleFight.new()
	r.setup([{"id": 1, "name": "A"}], h.tee, h.cup, 0, [], 3, CombatRules.Clear.BOSS)
	r.setup_boss(plan)
	r.start()
	var field := WindField.from_hole(h)
	var rev := field.rev
	r.apply_wind(field)
	var now := r.wind_now()
	_check((field.lanes[0].dir as Vector2).is_equal_approx(now[0].dir) and (field.lanes[1].dir as Vector2).is_equal_approx(now[1].dir)
			and (field.lanes[0].dir as Vector2).is_equal_approx(field.lanes[1].dir) and field.rev > rev,
			"the wind of the round is laid on the hole's lanes: both blow the same way across")
	rev = field.rev
	r.apply_wind(field)
	_check(field.rev == rev, "laying the same wind again changes nothing")
	var mid: Vector2 = field.lanes[1].c
	var push := field.accel_at(Vector3(mid.x, 0.05, mid.y))
	_check(is_equal_approx(push.length(), 1.5) and Vector2(push.x, push.z).normalized().is_equal_approx(now[1].dir),
			"a ball in the lane is pushed the way he turned it, at the lane's strength")
	r.stage = BossFight.LANE
	r.defeated = true
	r.apply_wind(field)
	_check(field.accel_at(Vector3(mid.x, 0.05, mid.y)).length() < 0.001 and field.rev > rev, "freed: the lanes push nothing")


func _lane_nodes(n: Node, out: Array) -> void:
	if n is WindLane:
		out.append(n)
	for c in n.get_children():
		_lane_nodes(c, out)


func _test_live() -> void:
	var h := HoleData.load_json("res://holes/eagle_test.json")
	_check(h != null and h.clear == "boss" and h.load_warnings.is_empty() and EagleFight.is_eagle(h)
			and EagleFight.eagle_plan(h).warnings.is_empty(), "the test arena loads as the eagle's boss hole, its plan whole")
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 6:
		await physics_frame
	var cp: CombatPlay = game.combat
	var b := cp.rules as EagleFight
	var field: WindField = game.ball.wind
	_check(b != null and field != null and cp.is_sealed(), "in play: an EagleFight on a field with wind, the cup sealed")
	if b == null or field == null:
		game.queue_free()
		return
	var same := func() -> bool:
		var now := b.wind_now()
		for i in field.lanes.size():
			if not (field.lanes[i].dir as Vector2).is_equal_approx(now[i].dir) or not is_equal_approx(float(field.lanes[i].accel), float(now[i].accel)):
				return false
		return field.lanes.size() == now.size()
	var first: Vector2 = field.lanes[0].dir
	_check(same.call() and field.lanes.all(func(l): return (l.dir as Vector2).is_equal_approx(first)),
			"the lanes blow the round's wind from the first putt: all one way across")
	_check(cp.boss_board == null and game.glance_text().contains("Wind-Eagle") and not game.glance_text().contains("Mound-King"),
			"no Mound-King on the field, and the HUD names the Wind-Eagle")
	var nodes := []
	_lane_nodes(game, nodes)
	_check(nodes.size() == field.lanes.size() and nodes.all(func(n): return not n.has_node("Horn")),
			"each lane is drawn, without a horn (the wind is his)")
	b.stage_round = 2
	cp._sync_boss()
	await process_frame
	await process_frame
	_check(same.call() and (field.lanes[0].dir as Vector2).is_equal_approx(-first), "the next round turns every lane the other way")
	_check(nodes.all(func(n): return (n as WindLane)._shown_rev == field.rev), "and the lanes' streaks follow")
	var inside := true
	for n in nodes:
		var lane: Dictionary = (n as WindLane).lane
		var ax: Vector2 = lane.ax
		var across := absf((lane.dir as Vector2).dot(ax)) < 0.5
		var reach: float = (n as WindLane)._gusts.mesh.custom_aabb.size.x / 2.0
		inside = inside and is_equal_approx(reach, (lane.half as Vector2).y if across else (lane.half as Vector2).x)
	_check(inside, "a lane blown across keeps its gusts inside it")
	b.stage = BossFight.LANE
	b.defeated = true
	cp._sync_boss()
	await process_frame
	await process_frame
	_check(same.call() and nodes.all(func(n): return not (n as WindLane)._gusts.visible and ((n as WindLane)._sheet == null or not (n as WindLane)._sheet.visible)),
			"freed: the lanes are still and show nothing")
	game.queue_free()
	await process_frame
