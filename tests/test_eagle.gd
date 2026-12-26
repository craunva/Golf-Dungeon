extends SceneTree
## Chapter 2 boss fight, step 1 (EagleFight, the Wind-Eagle's wind):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_eagle.gd
## The wind he sets each round (across, round the eye, out from the gate,
## calm once he is freed), that it holds through the golfers' turn, starts
## over after a wipe, is the same on a co-op copy, and turns the real lanes
## of the test arena in play. His attacks that follow the wind (build step
## 2): the gust's push over the downwind half, the gale's lee behind a stone
## that swaps sides with the ring, the wingbeat's one-ball mooring rings.
## The great horns (build step 3): a horn knocked over stills its lane from
## the next round, and stands again after a wipe. His boards (build step 4):
## the wing he holds out shows the wind, wings raised for a marked attack,
## down in the gateway for the storm, a tail feather lost a hit, freed gold.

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
# A standing stone north-east of the eye, and the mooring spots.
const STONE := Vector3(5, 0, -15)
const RINGS := [Vector3(6, 0, -15), Vector3(6, 0, -5), Vector3(-6, 0, -5), Vector3(-6, 0, -15)]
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
	_test_cues()
	_test_gust()
	_test_gale()
	_test_wingbeat()
	_test_horns()
	_test_field()
	await _test_gate()
	await _test_live()
	await _test_open_rim()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## `bare`: no guards (only his own attacks), one standing stone and the
## mooring spots, starting in phase `stage`.
func _fight(entries: Array, hearts := 3, bare := false, stage := 1) -> EagleFight:
	var r := EagleFight.new()
	var enemies := [] if bare else [
		{"id": 10, "kind": CombatRules.SHIELD, "pos": Vector3(-5, 0, -9), "r": 0},
		{"id": 11, "kind": CombatRules.CASTER, "pos": Vector3(6, 0, -11), "r": 0},
		{"id": 12, "kind": CombatRules.RUNE_STONE, "pos": Vector3(-3, 0, -17), "r": 0}]
	r.setup(entries, Vector3.ZERO, C1, 0, enemies, hearts, CombatRules.Clear.BOSS)
	r.setup_boss({"at": GATE, "r": 0, "arena": 20.0, "cups": {1: C1, 2: C2, 3: C3}, "lane_cup": LAST,
			"steps": {1: S1, 2: S2, 3: S3}, "guards": {} if bare else {10: 1, 11: 2, 12: 3}, "need": {},
			"blockers": [{"pos": STONE, "radius": 0.4}] if bare else [], "rings": RINGS.duplicate() if bare else [],
			"item_stage": {},
			"eagle": {"lanes": LANES.duplicate(true), "eye": EYE, "horns": {} if bare else {12: 3}}})
	r.stage = stage
	r.cup = r.stage_cup(stage)
	r.start()
	return r


func _boss_mark(r: BossFight) -> Dictionary:
	for m in r.marks:
		if int(m.enemy) == BossFight.BOSS_ID:
			return m
	return {}


func _golds(m: Dictionary) -> Array:
	return (m.get("cut", []) as Array).filter(func(c): return String(c.get("color", "")) == "gold").map(func(c): return c.center)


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
	var r := _fight([{"id": 1, "name": "A", "hearts": 20, "max_hearts": 20}])
	var east := Vector2(1, 0)
	_check(r.wind_kind() == EagleFight.ACROSS and _dirs(r) == [east, east, east, east] and _accels(r) == [1.0, 1.5, 1.0, 1.0],
			"phase 1, round 1: every lane blows across the field (to the eagle's left), each at its own strength")
	r.shot_done(1, r.round, SAFE, false)
	_next(r)
	_check(_dirs(r) == [-east, -east, -east, -east], "round 2: the wind blows back the other way")
	_next(r)
	_check(_dirs(r) == [east, east, east, east], "round 3: and back again")
	_check(_boss_mark(r).is_empty(), "no gust is marked on an odd round")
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
	# Both lose their last heart: the fight starts over.
	r.shot_done(1, r.round, r.player(1).pos, false, 1, [], 1)
	r.shot_done(2, r.round, r.player(2).pos, false, 1, [], 1)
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


func _test_cues() -> void:
	print("His sounds")
	var r := _fight([{"id": 1, "name": "A"}])
	r.stage_round = EagleFight.GUST_EVERY
	var gust := r.boss_mark()
	r.stage = 2
	r.stage_round = BossFight.GALE_EVERY
	var gale := r.boss_mark()
	r.stage = 3
	r.stage_round = BossFight.SLAM_EVERY
	var beat := r.boss_mark()
	_check(EagleFight.attack_cue(gust) == "gust" and EagleFight.attack_cue(gale) == "gale" and EagleFight.attack_cue(beat) == "wingbeat",
			"each attack fires with its own sound: gust, gale, wingbeat")


func _test_gust() -> void:
	var r := _fight([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], 3, true)
	_check(_boss_mark(r).is_empty(), "phase 1, round 1: no attack yet")
	_next(r)
	var g := _boss_mark(r)
	var wind := r.across_dir()
	_check(not g.is_empty() and g.kind == "wedge" and g.effect == "push" and g.color == "yellow"
			and Vector2(g.dir.x, g.dir.z).is_equal_approx(wind) and wind == Vector2(-1, 0),
			"round 2: a yellow gust is marked over the half of the field the wind blows to")
	var down := Vector3(-4, 0, -6)
	var up := Vector3(4, 0, -6)
	r.shot_done(1, r.round, down, false)
	r.shot_done(2, r.round, up, false)
	_check(_boss_mark(r) == g, "it stays marked through the golfers' turn")
	r.enemy_phase()
	_check(r.player(1).pos.is_equal_approx(down + Vector3(-EagleFight.GUST_PUSH, 0, 0)) and r.player(1).hearts == 3,
			"a ball resting downwind slides 2 m with the wind, unhurt")
	_check(r.player(2).pos == up and r.player(2).hearts == 3, "a ball in the upwind half is left alone")
	r.next_round()
	_check(_boss_mark(r).is_empty(), "round 3: no gust")
	_next(r)
	# By the open rim: the slide would carry the ball over.
	r.slide_fn = func(from: Vector3, dir: Vector3, _dist: float) -> Dictionary:
		return {"pos": from + dir * 0.5, "dist": 0.5, "fell": true}
	var rim := Vector3(-9, 0, -6)
	var before := int(r.player(1).strokes)
	r.shot_done(1, r.round, rim, false)
	r.shot_done(2, r.round, up, false)
	r.enemy_phase()
	_check(r.player(1).hearts == 3 and r.player(1).pos == rim and r.player(1).strokes == before + 2 and r.player(2).hearts == 3,
			"round 4: a ball the gust slides over the rim costs one more stroke, no heart, and stays where it lay")


func _test_gale() -> void:
	var r := _fight([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], 3, true, 2)
	_check(_boss_mark(r).is_empty(), "phase 2, round 1: no gale")
	_next(r)
	var g := _boss_mark(r)
	var d := r.ring_dir(Vector2(STONE.x, STONE.z))
	var u := Vector3(d.x, 0, d.y)
	_check(not g.is_empty() and g.kind == "field" and g.effect == "push_damage" and g.color == "purple"
			and (g.cut as Array).any(func(c): return String(c.kind) == "strip" and (c.a as Vector3) == STONE and ((c.b as Vector3) - STONE).normalized().is_equal_approx(u)),
			"round 2: a purple gale over the whole field, with a strip of lee downwind of the stone")
	var lee := STONE + u * 1.5
	var windward := STONE - u * 1.5
	var carry := r.ring_dir(Vector2(windward.x, windward.z))
	r.shot_done(1, r.round, lee, false)
	r.shot_done(2, r.round, windward, false)
	r.enemy_phase()
	_check(r.player(1).hearts == 3 and r.player(1).pos == lee, "a ball in the lee is safe")
	_check(r.player(2).hearts == 2 and r.player(2).pos.is_equal_approx(windward + Vector3(carry.x, 0, carry.y) * BossFight.GALE_PUSH),
			"a ball on the windward side loses a heart and is carried round the ring")
	r.next_round()
	_next(r)
	var back := r.ring_dir(Vector2(STONE.x, STONE.z))
	_check(back.is_equal_approx(-d), "round 4: the ring has reversed")
	r.shot_done(1, r.round, lee, false)
	r.shot_done(2, r.round, windward, false)
	r.enemy_phase()
	_check(r.player(1).hearts == 2 and r.player(2).hearts == 2 and r.player(2).pos == windward,
			"and the lee has moved to the stone's other side: the first ball is hit, the second sheltered")


func _test_wingbeat() -> void:
	var r := _fight([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], 3, true, 3)
	_next(r)
	_check(_boss_mark(r).is_empty(), "phase 3, round 2: no wingbeat")
	_next(r)
	var w := _boss_mark(r)
	_check(not w.is_empty() and w.kind == "field" and w.effect == "damage" and w.color == "red" and _golds(w) == [RINGS[0], RINGS[1]],
			"round 3: a red wingbeat over the whole field, a gold mooring ring for each of the two golfers")
	r.shot_done(1, r.round, RINGS[0] + Vector3(0.2, 0, 0), false)
	r.shot_done(2, r.round, RINGS[0] - Vector3(0.2, 0, 0), false)
	r.enemy_phase()
	_check(r.player(1).hearts == 2 and r.player(2).hearts == 2, "two balls in one ring are both hit")
	r.next_round()
	_next(r)
	_next(r)
	w = _boss_mark(r)
	_check(_golds(w) == [RINGS[1], RINGS[2]], "round 6: the rings have moved one stone on")
	r.shot_done(1, r.round, RINGS[1], false)
	r.shot_done(2, r.round, RINGS[2] + Vector3(0, 0, 0.5), false)
	r.enemy_phase()
	_check(r.player(1).hearts == 2 and r.player(2).hearts == 2, "one ball to a ring: both are moored")
	r.next_round()
	_next(r)
	_next(r)
	r.shot_done(1, r.round, RINGS[2], false)
	r.shot_done(2, r.round, RINGS[0], false)
	r.enemy_phase()
	_check(r.player(1).hearts == 2 and r.player(2).hearts == 1, "round 9: a ball at a stone with no ring this time is hit")
	var late := _fight([{"id": 1, "name": "A"}], 3, true, 3)
	late.stage_round = 29
	_next(late)
	_check(late.stage_round == 30 and _golds(_boss_mark(late)).size() == 2, "round 30: the rings never stop appearing (the storm is the clock)")
	var solo := _fight([{"id": 1, "name": "A"}], 3, true, 3)
	_next(solo)
	_next(solo)
	_check(_golds(_boss_mark(solo)).size() == 2, "a golfer alone gets two rings to choose from")
	var copy := CombatRules.from_dict(solo.to_dict()) as EagleFight
	_check(copy != null and _golds(_boss_mark(copy)) == _golds(_boss_mark(solo)), "the co-op copy carries the marked wingbeat")


func _test_horns() -> void:
	var r := _fight([{"id": 1, "name": "A", "hearts": 9, "max_hearts": 9}], 3, false, 3)
	_check(_accels(r) == [1.0, 1.5, 1.0, 1.0] and r.stilled.is_empty(), "phase 3: every lane blows while its horn stands")
	r.shot_done(1, r.round, SAFE, false, 0, [12])
	_check(not r.enemy(12).alive and _accels(r) == [1.0, 1.5, 1.0, 1.0] and r.news.any(func(n): return String(n).contains("great horn")),
			"a great horn knocked over: its lane blows on while the round lasts")
	_next(r)
	var now := r.wind_now()
	_check(float(now[3].accel) == 0.0 and is_equal_approx(float(now[0].accel), 1.15) and is_equal_approx(float(now[1].accel), 1.725) and r.stilled == [3],
			"from the next round its lane is still, and the others blow on, harder")
	var copy := CombatRules.from_dict(r.to_dict()) as EagleFight
	_check(copy != null and copy.wind_now() == now, "the co-op copy has the stilled lane")
	var field := WindField.new()
	for l in LANES:
		field.lanes.append({"c": l.c, "ax": l.ax, "dir": l.ax, "accel": l.accel, "y": 0.0, "half": Vector2(1.5, 4.5)})
	r.apply_wind(field)
	var mid: Vector2 = LANES[3].c
	_check(field.accel_at(Vector3(mid.x, 0.05, mid.y)).length() < 0.001 and field.accel_at(Vector3(LANES[0].c.x, 0.05, LANES[0].c.y)).length() > 1.0,
			"a ball in the stilled lane is not pushed; one in another lane is")
	var w := _fight([{"id": 1, "name": "A", "hearts": 1}], 3, false, 3)
	w.shot_done(1, w.round, SAFE, false, 0, [12])
	_next(w)
	_check(w.stilled == [3], "(a horn down before a wipe)")
	w.shot_done(1, w.round, w.player(1).pos, false, 1, [], 1)
	w.enemy_phase()
	w.next_round()
	w.stage = 3
	_check(w.restarts == 1 and w.enemy(12).alive and w.stilled.is_empty() and _accels(w) == [1.0, 1.5, 1.0, 1.0],
			"a wipe stands the horns up again: every lane blows")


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
	# Two phase 3 rune stones: one beside the first lane, one far from both.
	for at: Vector3 in [Vector3(2, 0, -9.8), Vector3(-2.2, 0, -9.6)]:
		var stone := CombatRules.enemy_object({"kind": CombatRules.RUNE_STONE, "pos": at, "r": 0})
		stone.params["stage"] = 3
		h.objects.append(stone)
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
	var horns: Dictionary = plan.eagle.horns
	_check(horns.size() == 1 and horns.values() == [0] and String(h.objects[int(horns.keys()[0])].type) == CombatRules.RUNE_STONE,
			"a phase 3 rune stone beside a lane is that lane's great horn; one out of reach is no lane's")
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


## With a gate of his own he brings its stone; on a course's gate (hole 18:
## boss params.gate false) he brings none and stands on the floor.
func _test_gate() -> void:
	print("His gate")
	var own := WindEagle.make()
	var guest := WindEagle.make(false)
	root.add_child(own)
	root.add_child(guest)
	await process_frame
	var shapes := func(e: WindEagle) -> int:
		return e.find_children("*", "CollisionShape3D", true, false).size()
	_check(shapes.call(own) == 3 and own.draws() == 3, "on his own gate: a kerb and two posts to bounce off, three draw calls")
	_check(shapes.call(guest) == 0 and guest.draws() == 2, "on a course's gate: no stone of his own, nothing for a ball to hit, two draw calls")
	_check(is_equal_approx(own._stand().y, WindEagle.PERCH) and is_equal_approx(guest._stand().y, WindEagle.PERCH),
			"either way he perches at the same height")
	own.show_state(WindEagle.SPREAD, true, 1)
	guest.show_state(WindEagle.SPREAD, true, 1)
	_check(is_equal_approx(own._stand().y, WindEagle.KERB.y) and guest._stand().y == 0.0 and guest._stand().z > 0.0,
			"down in the gateway he stands on his kerb, or on the floor before a course's doorway")
	own.free()
	guest.free()


func _test_live() -> void:
	var h := HoleData.load_json("res://holes/eagle_test.json")
	# A portcullis held shut until he is freed (as on hole 18), out of the way.
	h.add_object("gate", 4, 0, -11, 0, {"hold": "boss", "width": 1.9})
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
	# Do the real lanes blow the wind of the fight as CombatPlay has it now?
	var same := func() -> bool:
		var now := (cp.rules as EagleFight).wind_now()
		for i in field.lanes.size():
			if not (field.lanes[i].dir as Vector2).is_equal_approx(now[i].dir) or not is_equal_approx(float(field.lanes[i].accel), float(now[i].accel)):
				return false
		return field.lanes.size() == now.size()
	var first: Vector2 = field.lanes[0].dir
	_check(same.call() and field.lanes.all(func(l): return (l.dir as Vector2).is_equal_approx(first)),
			"the lanes blow the round's wind from the first putt: all one way across")
	_check(cp.boss_board == null and game.glance_text().contains("Wind-Eagle") and not game.glance_text().contains("Mound-King"),
			"no Mound-King on the field, and the HUD names the Wind-Eagle")
	var eagle := cp.eagle_board
	_check(eagle != null and eagle.draws() <= 4, "the Wind-Eagle is on his gate, in %d draw calls (gate, figure, tail)" % (eagle.draws() if eagle else 0))
	if eagle == null:
		game.queue_free()
		return
	var right := Vector2(eagle.transform.basis.x.x, eagle.transform.basis.x.z)
	var ahead := Vector2(eagle.transform.basis.z.x, eagle.transform.basis.z.z)
	_check(eagle.pose_for(right) == WindEagle.OUT_R and eagle.pose_for(-right) == WindEagle.OUT_L
			and eagle.pose_for(ahead) == WindEagle.SPREAD and eagle.pose_for(Vector2.ZERO) == WindEagle.TUCKED,
			"his pose for a wind: the wing on that side out, both spread for a wind from him, folded in a calm")
	_check(eagle.pose in [WindEagle.OUT_L, WindEagle.OUT_R] and eagle.pose == eagle.pose_for(b.shown_wind())
			and not eagle.grounded and eagle.feathers == 3 and not eagle.freed,
			"round 1: he holds out the wing the wind blows to (%s), three tail feathers under him" % eagle.pose)
	var first_pose := eagle.pose
	var horn_lanes := {}
	var horn_looks := true
	for id in b.plan.eagle.horns:
		horn_lanes[int(b.plan.eagle.horns[id])] = true
		horn_looks = horn_looks and (cp.cutouts[int(id)] as Cutout).look == "great_horn"
	_check(horn_lanes.size() == (b.plan.eagle.horns as Dictionary).size() and horn_lanes.size() >= 1 and horn_looks,
			"each great horn has a lane of its own, and wears the horn's picture")
	var nodes := []
	_lane_nodes(game, nodes)
	_check(nodes.size() == field.lanes.size() and nodes.all(func(n): return not n.has_node("Horn") and n.has_node("Vane/Pennant")),
			"each lane is drawn with a weather vane and no horn (the wind is his)")
	var streams := func() -> bool:
		for n in nodes:
			var pennant := (n as Node3D).get_node("Vane/Pennant") as Node3D
			var to := pennant.global_transform.basis * Vector3(0, 0, -1)
			var d: Vector2 = (n as WindLane).lane.dir
			if Vector2(to.x, to.z).normalized().distance_to(d) > 0.01 or absf(to.y) > 0.01:
				return false
		return true
	_check(streams.call(), "every vane's pennant streams the way its lane blows")
	b.stage_round = 2
	cp._sync_boss()
	await process_frame
	await process_frame
	_check(same.call() and (field.lanes[0].dir as Vector2).is_equal_approx(-first), "the next round turns every lane the other way")
	_check(eagle.pose != first_pose and eagle.pose in [WindEagle.OUT_L, WindEagle.OUT_R], "and he holds out the other wing (%s)" % eagle.pose)
	_check(nodes.all(func(n): return (n as WindLane)._shown_rev == field.rev) and streams.call(), "and the lanes' streaks and pennants follow")
	var inside := true
	for n in nodes:
		var lane: Dictionary = (n as WindLane).lane
		var ax: Vector2 = lane.ax
		var across := absf((lane.dir as Vector2).dot(ax)) < 0.5
		var reach: float = (n as WindLane)._gusts.mesh.custom_aabb.size.x / 2.0
		inside = inside and is_equal_approx(reach, (lane.half as Vector2).y if across else (lane.half as Vector2).x)
	_check(inside, "a lane blown across keeps its gusts inside it")
	# The real fight: a round on (his gust is drawn), then a hit.
	b.stage_round = 1
	cp._sync_boss()
	cp.referee.rules.enemy_phase()
	cp.referee.rules.next_round()
	cp.referee._emit()
	for i in 6:
		await physics_frame
	var zone := false
	for z in cp._marks_root.get_children():
		zone = zone or int(z.get_meta("cells", 0)) > 0
	_check((cp.rules as EagleFight).stage_round == 2 and zone and same.call(), "round 2 in play: the wind has turned and his gust is drawn on the floor")
	_check(CombatSound.played.has("veer") and not CombatSound.played.has("screech"), "the wind's turn is heard as a soft swish")
	_check(eagle.pose == WindEagle.RAISED, "his wings are raised while the gust is marked")
	for e in (cp.rules as EagleFight).live_guards():
		cp.referee.rules.knock(e.id)
		(cp.cutouts[e.id] as Cutout).knock_down()
	cp.referee._emit()
	for i in 3:
		await physics_frame
	var cup1: Vector3 = (cp.rules as EagleFight).stage_cup(1)
	game.ball.place(cup1 + Vector3(0, 0, 0.8))
	for i in 3:
		await physics_frame
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.8))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 15000 and (cp.rules as EagleFight).stage == 1:
		await physics_frame
	for i in 6:
		await physics_frame
	b = cp.rules as EagleFight
	var turns := []
	for l in field.lanes:
		turns.append(signf(((l.c as Vector2) - (b.plan.eagle.eye as Vector2)).cross(l.dir)))
	_check(b.stage == 2 and b.wind_kind() == EagleFight.ROUND and same.call() and turns.min() == turns.max() and streams.call(),
			"holing the first cup lands the hit, and the lanes blow round the eye (stage %d)" % b.stage)
	_check(eagle.feathers == 2 and not eagle.grounded and eagle.pose in [WindEagle.OUT_L, WindEagle.OUT_R],
			"the hit costs him a tail feather; a wing shows the ring's wind")
	_check(CombatSound.played.has("screech"), "and he cries out")
	b.stage = BossFight.STAGES
	b.stage_round = 1
	cp._sync_boss()
	_check(eagle.grounded and eagle.pose == WindEagle.SPREAD, "phase 3: he is down in the gateway, wings spread into the storm")
	b.stage = BossFight.LANE
	b.defeated = true
	cp._sync_boss()
	await process_frame
	await process_frame
	var droop := true
	for n in nodes:
		var to := ((n as Node3D).get_node("Vane/Pennant") as Node3D).global_transform.basis * Vector3(0, 0, -1)
		droop = droop and to.y < -0.9
	_check(same.call() and nodes.all(func(n): return not (n as WindLane)._gusts.visible) and droop,
			"freed: the lanes are still and show nothing, and the pennants hang")
	_check(eagle.freed and not eagle.grounded and eagle.pose == WindEagle.TUCKED and eagle._figure_key() == "gold_tucked",
			"and he is back on his gate, gold, wings folded")
	_check(cp.boss_gates.size() == 1 and (cp.boss_gates[0] as MovingPart).is_open(), "and the portcullis he held shut is released")
	b.stage = 1
	b.stage_round = 1
	b.defeated = false
	b.hits_landed = 0
	cp._sync_boss()
	_check(not eagle.freed and eagle.feathers == 3 and not eagle.grounded and eagle._figure_key().begins_with("dark"),
			"the fight from the start: dark again, with all his feathers")
	_check(not (cp.boss_gates[0] as MovingPart).is_open(), "and the portcullis is shut again")
	game.queue_free()
	await process_frame


## Casey's answers 4 and 5 (2026-12-22): the rim is open, and his Gust may
## slide a resting ball off it for a heart. On a round green as the hole 18
## tool lays one (the tool's own output, not the saved hole, which Casey may
## edit): small floor out to a round edge, kerbs only by the tee and cups.
func _test_open_rim() -> void:
	print("The open rim")
	var tool := load("res://tools/make_eagles_field.gd") as GDScript
	var h: HoleData = tool.call("make")
	var eye: Vector3 = tool.get_script_constant_map()["EYE"]
	var radius: float = tool.get_script_constant_map()["RADIUS"]
	_check(EagleFight.is_eagle(h) and EagleFight.eagle_plan(h).warnings.is_empty() and HoleValidator.check(h, false).ok,
			"the tool's round green is a whole eagle hole")
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 8:
		await physics_frame
	var cp: CombatPlay = game.combat
	# 30 degrees south of west: open rim. Due west: the kerb behind cup 1.
	var open_at := eye + Vector3(-cos(PI / 6.0), 0, sin(PI / 6.0)) * (radius - 1.0)
	var kerb_at := eye + Vector3(-(radius - 1.4), 0, -0.6)
	var off: Dictionary = cp.slide(open_at, Vector3(-1, 0, 0), EagleFight.GUST_PUSH)
	var held: Dictionary = cp.slide(kerb_at, Vector3(-1, 0, 0), EagleFight.GUST_PUSH)
	var across: Dictionary = cp.slide(eye + Vector3(radius - 3.0, 0, 4.0), Vector3(1, 0, 0), 1.0)
	_check(off.fell and not off.trap and float(off.dist) < EagleFight.GUST_PUSH, "a slide towards the open rim runs out of floor (after %.2f m)" % float(off.dist))
	_check(not held.fell and float(held.dist) < EagleFight.GUST_PUSH and float(held.dist) > 0.5, "a kerb stops it (after %.2f m)" % float(held.dist))
	_check(not across.fell and is_equal_approx(float(across.dist), 1.0), "and it crosses from the tiles onto the small floor without a catch")
	var rr := cp.referee.rules as EagleFight
	rr.enemy_phase()
	rr.next_round()
	var hearts := int(rr.player(1).hearts)
	var strokes := int(rr.player(1).strokes)
	rr.shot_done(1, rr.round, open_at, false)
	var gust := not rr.boss_mark().is_empty() and rr.across_dir().x < 0.0
	rr.enemy_phase()
	_check(gust and int(rr.player(1).hearts) == hearts and int(rr.player(1).strokes) == strokes + 2 and (rr.player(1).pos as Vector3).is_equal_approx(open_at),
			"his gust slides a ball resting there over the rim: one more stroke, no heart, and the ball is put back where it lay")
	game.queue_free()
	await process_frame
