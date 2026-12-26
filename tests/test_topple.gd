extends SceneTree
## The combat test holes' own rules (Casey, 2026-12-24):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_topple.gd
## Enemies that fall on each other (`topples`), the summoner, the caster that
## guards one spot (`ward`), that enemies without those params play as before,
## and one putt of each in the game.

const Tests := preload("res://tools/make_combat_tests.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_chain()
	await _test_flat_falls()
	_test_summoner()
	_test_ward()
	_test_holes()
	await _test_live_topple()
	await _test_live_raise()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _e(id: int, x: float, z: float, more := {}) -> Dictionary:
	var e := {"id": id, "kind": CombatRules.SLIME, "pos": Vector3(x, 0, z), "r": 0, "alive": true, "topples": true}
	e.merge(more, true)
	return e


func _ids(chain: Array) -> Array:
	return chain.map(func(l): return l.id)


func _test_chain() -> void:
	print("Falling on each other")
	var row := [_e(1, 0, -4), _e(2, 0, -4.4), _e(3, 0.2, -4.75), _e(4, 0, -6.5)]
	var c := CombatRules.topple_chain(row, 1, Vector3.FORWARD)
	_check(_ids(c) == [2, 3], "a row hit along its length goes down to the last it reaches %s" % [_ids(c)])
	_check(c[1].after > c[0].after and c[0].after > 0.0, "one after another")
	_check(c.all(func(l): return (l.dir as Vector3).is_equal_approx(Vector3.FORWARD)), "each flat on its back, though they stand askew")
	_check(_ids(CombatRules.topple_chain(row, 2, Vector3(1, 0, 0.2))) == [1], "a glancing hit still drops it on its face, on the one in front")
	var abreast := [_e(1, 0, -4), _e(2, 0.45, -4)]
	_check(CombatRules.topple_chain(abreast, 1, Vector3.RIGHT).is_empty(), "side by side, none falls on the other")
	var turned := [_e(1, 0, -4), _e(2, 0.1, -4.4, {"r": 60})]
	var way: Vector3 = CombatRules.topple_chain(turned, 1, Vector3.FORWARD)[0].dir
	_check(way.is_equal_approx(-CombatRules.facing(60)), "one turned another way falls along its own facing")
	_check(_ids(CombatRules.topple_chain(row, 3, Vector3.BACK)) == [2, 1], "and it works from the other end")
	row[1].alive = false
	_check(CombatRules.topple_chain(row, 1, Vector3.FORWARD).is_empty(), "a gap where one is down already stops it")
	row[1].alive = true
	row[1].topples = false
	_check(CombatRules.topple_chain(row, 1, Vector3.FORWARD).is_empty(), "an ordinary enemy is not taken down")
	_check(CombatRules.topple_chain([_e(1, 0, -4, {"topples": false}), _e(2, 0, -4.4)], 1, Vector3.FORWARD).is_empty(), "nor does it take one down")
	_check(CombatRules.topple_chain([_e(1, 0, -4), _e(2, 0, -4.4, {"pos": Vector3(0, 0.5, -4.4)})], 1, Vector3.FORWARD).is_empty(), "one on a higher floor is out of reach")


## Casey, 2026-12-26: every cutout, on any hole, lands on its face or back.
func _test_flat_falls() -> void:
	print("Falling flat")
	var ok := true
	for turn in [0, 35, 90, 200]:
		for deg in range(0, 360, 30):
			var c := Cutout.make(1, CombatRules.SLIME)
			c.rotation.y = deg_to_rad(turn)
			root.add_child(c)
			var push := Vector3(sin(deg_to_rad(deg + 7)), 0, cos(deg_to_rad(deg + 7)))
			if deg % 60 == 0:
				c.knock_down(c.global_position - push)
			else:
				c.knock_down(Vector3.INF, push)
			c._tween.custom_step(Cutout.TIP_TIME * 0.5)
			var top: Vector3 = c._tipper.global_transform.basis.y
			var flat := Vector3(top.x, 0, top.z)
			ok = ok and flat.length() > 0.01 and absf(flat.normalized().dot(c.facing())) > 0.999 and flat.dot(push) > 0.0
			c.free()
	_check(ok, "whichever way it is hit, it goes over forwards or backwards, away from the ball")
	await process_frame


func _rules(enemies: Array) -> CombatRules:
	var r := CombatRules.new()
	r.setup([{"id": 1, "name": "A"}], Vector3.ZERO, Vector3(0, 0, -10), 9, enemies, 3, CombatRules.Clear.SEALED)
	r.start()
	return r


func _round(r: CombatRules, knocked := [], at := Vector3(4, 0, 0)) -> void:
	r.shot_done(1, r.round, at, false, 0, knocked)
	r.enemy_phase()
	r.next_round()


func _raises(r: CombatRules) -> Array:
	return r.marks.filter(func(m): return m.has("raise")).map(func(m): return m.raise)


func _test_summoner() -> void:
	print("The summoner")
	var list := [{"id": 1, "kind": CombatRules.SUMMONER, "pos": Vector3(0, 0, -8)},
			{"id": 2, "kind": CombatRules.SLIME, "pos": Vector3(0, 0, -6)}, {"id": 3, "kind": CombatRules.SLIME, "pos": Vector3(0, 0, -3)}]
	var r := _rules(list)
	_check(_raises(r).is_empty() and r.marks.size() == 2, "with nobody down he marks nothing")
	_round(r, [3, 2])
	_check(_raises(r) == [2] and r.marks[0].color == "blue", "the second round he marks the fallen one nearest to him, in blue")
	r.shot_done(1, 2, Vector3(4, 0, 0), false)
	r.enemy_phase()
	_check(r.enemy(2).alive and not r.enemy(3).alive and r.enemy(2).raised == 2 and r.player(1).hearts == 3, "it stands up in the enemy phase, and nobody is hurt")
	r.next_round()
	_check(_raises(r).is_empty() and r.marks.size() == 1, "the third round he rests, the raised slime marks its zone again")
	_round(r)
	_check(_raises(r) == [3], "the fourth he raises again")
	_round(r, [1])
	_check(not r.enemy(3).alive, "toppled first, he raises nobody")
	_round(r)
	_check(_raises(r).is_empty(), "or ever again")
	var b := _rules(list)
	_round(b, [2])
	_round(b, [], Vector3(0.2, 0, -6.1))
	_check(not b.enemy(2).alive and b.player(1).hearts == 3, "a ball resting in the ring keeps the fallen one down")
	var copy := CombatRules.from_dict(r.to_dict())
	_check(copy.enemy(2).get("raised", 0) == 2, "co-op copies carry who was raised")


func _test_ward() -> void:
	print("The caster that guards a spot")
	var h := HoleData.test_hole()
	h.add_object("caster", 0, 0, -1, 90, {"ward": [0.0, -1.0], "ward_radius": 0.6, "topples": true})
	h.add_object("caster", 0, 0, -1, 90)
	var list := CombatRules.enemies_from_hole(HoleData.from_json(h.to_json()))
	var at: Vector3 = list[0].pos + Vector3(-1, 0, 0)
	_check((list[0].ward as Vector3).distance_to(at) < 0.01 and list[0].topples, "a saved hole keeps its spot, turned with the caster")
	_check(not list[1].has("ward") and not list[1].has("topples"), "a plain caster has neither")
	var r := _rules(list)
	for i in 2:
		_check(r.marks.size() == 2 and (r.marks[0].center as Vector3).distance_to(at) < 0.01 and is_equal_approx(r.marks[0].radius, 0.6)
				and r.marks[1].center == r.player(1).pos, "round %d: it burns its spot, the plain one the ball" % r.round)
		_round(r)


## Only that the saved holes work: Casey may edit them.
func _test_holes() -> void:
	print("The three holes")
	for n in Tests.NAMES:
		var h := HoleData.load_json("res://holes/combat_test_%d.json" % n)
		_check(h != null and h.load_warnings.is_empty() and HoleValidator.check(h).ok, "combat test %d loads and passes validation" % n)


func _start(n: int) -> Node:
	CombatReferee.enemy_phase_time = 0.1
	CombatReferee.settle_time = 0.05
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = Tests.make(n)
	root.add_child(game)
	current_scene = game
	for i in 20:
		await physics_frame
	return game


## One putt, `shot` = [degrees, m/s]; until the next round starts.
func _putt(game: Node, shot: Array) -> void:
	var cp: CombatPlay = game.combat
	var rnd := cp.rules.round
	var a := deg_to_rad(shot[0])
	game.take_putt(Vector3(sin(a), 0, -cos(a)), shot[1])
	for i in 2000:
		await physics_frame
		if cp.rules.round > rnd or cp.rules.is_finished():
			return


func _test_live_topple() -> void:
	print("One putt, two down")
	var game := await _start(1)
	var cp: CombatPlay = game.combat
	await _putt(game, Tests.SOLVE[1][0])
	for i in 60:
		await physics_frame
	var down := cp.rules.enemies.filter(func(e): return not e.alive)
	_check(down.size() == 2 and down.all(func(e): return cp.cutouts[e.id].knocked), "the first slime takes the second down (%d down)" % down.size())
	_check(cp.is_sealed(), "the cup stays sealed while others stand")
	game.reset_hole()
	await physics_frame
	_check(cp.rules.alive_enemies() == cp.cutouts.size() and cp.cutouts.values().all(func(c): return not c.knocked), "starting over stands them all up")
	game.queue_free()
	await process_frame


func _test_live_raise() -> void:
	print("Raised in play")
	var game := await _start(3)
	var cp: CombatPlay = game.combat
	await _putt(game, Tests.SOLVE[3][0])
	var ring := cp.rules.marks.filter(func(m): return m.has("raise"))
	_check(ring.size() == 1, "after the first group falls the summoner marks one of them")
	if ring.size() == 1:
		var id := int(ring[0].raise)
		await _putt(game, [180, 0.6])
		for i in 60:
			await physics_frame
		var c: Cutout = cp.cutouts[id]
		_check(cp.rules.enemy(id).alive and not c.knocked and c.collision_layer == 1 and c._tipper.scale.is_equal_approx(Vector3.ONE),
				"it is back on its stand, solid, a round later")
	game.queue_free()
	await process_frame
