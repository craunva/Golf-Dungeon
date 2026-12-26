extends SceneTree
## The Longest Night's boss, the Pile of Prank Presents (PrankFight, Casey 2026-12-20):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_prank.gd
## Waves of presents: a touch pops one and what it held is on the square; a
## popped wave marks the next for a round before it lands; the cup is in the
## last wave; released enemies carry over; co-op extras; a wipe wraps the
## whole pile up again; a dragging wave draws snowballs. Then the pieces in
## real play: a present pops for a rolling ball, a pit under one opens and
## swallows a ball, and the chapter's own boss hole loads.

var failures := 0

const TEE := Vector3.ZERO
const CUP := Vector3(0, 0, -12)
const PILE := Vector3(0, 0, -15)
# Out of every enemy's reach.
const SAFE := Vector3(8, 0, 0)
const SAFE2 := Vector3(9, 0, 0)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_plan()
	_test_waves()
	_test_contents()
	_test_cup_and_win()
	_test_coop()
	_test_wipe()
	_test_drag()
	_test_copy()
	await _test_live()
	_test_chapter_hole()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## A small fight: wave 1 a snowman (object 0), a pit (1), a lantern (2) and,
## for two golfers, another snowman (3); wave 2 a nutcracker (4) and a snow
## burst (5); the cup's present comes with wave 2.
func _hole() -> HoleData:
	var h := HoleData.new()
	h.clear = "boss"
	h.tee = TEE
	h.cup = CUP
	var at := func(type: String, x: float, z: float, params: Dictionary) -> void:
		var c := Vector2i(roundi(x / TileCatalog.CELL), roundi(z / TileCatalog.CELL))
		params["offset"] = [x - c.x * TileCatalog.CELL, z - c.y * TileCatalog.CELL]
		h.objects.append({"type": type, "x": c.x, "y": 0, "z": c.y, "r": 0, "params": params})
	at.call("snowman", -2.0, -4.0, {"wave": 1})
	at.call("prank_present", 2.0, -4.0, {"wave": 1, "holds": "pit"})
	at.call("lantern", 0.0, -6.0, {"wave": 1})
	at.call("snowman", 3.0, -6.0, {"wave": 1, "min_players": 2})
	at.call("nutcracker", -2.0, -8.0, {"wave": 2})
	at.call("prank_present", 2.0, -8.0, {"wave": 2, "holds": "snow"})
	at.call("prank_pile", PILE.x, PILE.z, {})
	return h


func _fight(entries: Array, h: HoleData = null) -> PrankFight:
	if h == null:
		h = _hole()
	var r := PrankFight.new()
	r.setup(entries, TEE, h.cup, 0, CombatRules.enemies_from_hole(h), 3, CombatRules.Clear.BOSS, CombatRules.items_from_hole(h),
			CombatRules.spots_from_hole(h))
	r.setup_boss(PrankFight.prank_plan(h))
	r.start()
	return r


func _one() -> Array:
	return [{"id": 1, "name": "Ann"}]


func _id(obj: int) -> int:
	return PrankFight.PRESENT_BASE + obj


func _next(r: PrankFight) -> void:
	r.enemy_phase()
	r.next_round()


## Ann putts to `pos`, touching these ids on the way.
func _putt(r: PrankFight, pos: Vector3, touched: Array = [], id := 1, holed := false) -> bool:
	return r.shot_done(id, r.round, pos, holed, 0, touched)


func _test_plan() -> void:
	print("the plan of a prank hole")
	var h := _hole()
	_check(PrankFight.is_prank(h), "a boss hole with a prank pile is a prank fight")
	var plain := _hole()
	plain.objects.pop_back()
	_check(not PrankFight.is_prank(plain), "and without the pile it is not")
	var p := PrankFight.prank_plan(h)
	_check(int(p.waves) == 2 and (p.presents as Array).size() == 7, "two waves, six presents and the cup's (%d, %d)" % [p.waves, p.presents.size()])
	var cup_pr: Dictionary = p.presents[-1]
	_check(cup_pr.holds == PrankFight.CUP and int(cup_pr.wave) == 2 and (cup_pr.pos as Vector3).distance_to(h.cup) < 0.01,
			"the cup's present is on the cup, in the last wave")
	_check((p.at as Vector3).distance_to(PILE) < 0.01, "the Lads sit at the pile")
	var ref := CombatReferee.new()
	ref.setup(_one(), h)
	_check(ref.rules is PrankFight, "the referee plays it by the prank rules")
	ref.free()


func _test_waves() -> void:
	print("waves")
	var r := _fight(_one())
	_check(r.wave == 1 and r.presents_left() == 3, "wave 1 is on the square: three presents alone (%d)" % r.presents_left())
	_check(r.present(_id(3)).state == PrankFight.ABSENT and r.enemy(3).get("absent", false), "the fourth needs two golfers")
	_check(r.present(_id(4)).state == PrankFight.WAIT and r.present(_id(6 + 1)).state == PrankFight.WAIT, "wave 2 and the cup's present are not out yet")
	_check(r.alive_enemies() == 0 and r.marks.is_empty(), "nothing stands and nothing is marked before a present pops")
	_check(r.cup_sealed(), "there is no cup to putt at")
	_check(not r.pop_present(_id(4)), "a present not on the square cannot be popped")
	_putt(r, Vector3(-2, 0, -3.5), [_id(0)])
	_check(r.present(_id(0)).state == PrankFight.POPPED and r.presents_left() == 2, "a touch pops a present")
	_next(r)
	_putt(r, Vector3(2, 0, -3.5), [_id(1)])
	_next(r)
	_check(not r.wave_coming(), "two of three popped: the next wave waits")
	var popped_in := r.round
	_putt(r, Vector3(0, 0, -5.5), [_id(2)])
	_check(r.wave_coming() and r.present(_id(4)).state == PrankFight.MARKED and r.present(_id(7)).state == PrankFight.MARKED,
			"the last pop marks wave 2, the cup's present with it")
	_check(r.wave == 1, "it has not landed")
	_next(r)
	_check(r.round == popped_in + 1 and r.present(_id(4)).state == PrankFight.MARKED, "the spots show for a whole round")
	_putt(r, Vector3(0, 0, -5))
	_next(r)
	_check(r.wave == 2 and r.present(_id(4)).state == PrankFight.LANDED and r.present(_id(5)).state == PrankFight.LANDED
			and r.present(_id(7)).state == PrankFight.LANDED, "and it lands at the start of the round after")
	_check(r.stage_round == 1, "the wave's rounds count from its landing")


func _test_contents() -> void:
	print("what the presents hold")
	var r := _fight(_one())
	var snowman := r.enemy(0)
	_check(not snowman.alive and not r.is_live(snowman), "a wrapped enemy is not on the square")
	_check(not r.knock(0, 1), "and cannot be knocked over")
	_putt(r, Vector3(-2, 0, -1), [_id(0)])
	_check(snowman.alive and r.is_live(snowman) and r.alive_enemies() == 1, "popped: the snowman stands where his present was")
	_check(not r.marks.any(func(m): return int(m.enemy) == 0), "he marks nothing in the round he appears")
	_next(r)
	_check(r.marks.any(func(m): return int(m.enemy) == 0), "and marks his first throw at the start of the next")
	# One stroke pops a present and knocks over what came out of it.
	var q := _fight(_one())
	_putt(q, Vector3(-2, 0, -3), [_id(0), 0])
	_check(q.present(_id(0)).state == PrankFight.POPPED and not q.enemy(0).alive, "a ball can pop a present and then knock over what was in it")
	# The lantern: dark and out of reach in its wrapping, lit once out.
	var lamp: Dictionary = {}
	for sp in r.spots:
		if int(sp.id) == 2:
			lamp = sp
	_check(not lamp.lit and lamp.get("wrapped", false), "a wrapped lantern is dark")
	_check(not r.light(2, 1), "a ball rolling by cannot light it")
	r.player(1).hearts = 2
	_putt(r, Vector3(0, 0, -5.6), [_id(2)])
	_check(lamp.lit and not lamp.get("wrapped", false), "popped: the lantern is lit")
	_check(r.marks.any(func(m): return int(m.get("spot", -1)) == 2 and m.effect == "heal"), "and its ring heals from this round on")
	r.enemy_phase()
	_check(r.player(1).hearts == 3, "resting in its ring gives the heart back")
	# A pit is a trap: it costs a heart, unlike a plain fall.
	var f := _fight(_one())
	f.shot_done(1, f.round, TEE, false, 1, [_id(1)], 1)
	_check(f.present(_id(1)).state == PrankFight.POPPED and f.player(1).hearts == 2 and f.player(1).strokes == 2,
			"a fall into a pit costs a heart and a stroke")


func _test_cup_and_win() -> void:
	print("the cup")
	var r := _fight(_one())
	for k in [0, 1, 2]:
		_putt(r, SAFE, [_id(k)])
		_next(r)
	_putt(r, SAFE)
	_next(r)
	_check(r.wave == 2 and r.cup_sealed(), "the last wave is down and the cup is still wrapped")
	_check(not _holed(r), "a ball cannot hole out while it is")
	_putt(r, Vector3(0, 0, -11), [_id(7)])
	_check(r.cup_open and not r.cup_sealed(), "popping the cup's present opens the cup at once")
	_check(r.present(_id(4)).state == PrankFight.LANDED and not r.is_finished(), "the rest of the wave can be left alone")
	_next(r)
	_putt(r, CUP, [], 1, true)
	_check(r.is_finished() and r.defeated and not r.wiped, "holing out ends the fight")
	var s: Dictionary = r.scoreboard()[0]
	_check(s.get("no_par", false) and int(s.over_par) == 0, "no par: strokes are on the card and nothing more")


func _holed(r: PrankFight) -> bool:
	var copy := CombatRules.from_dict(r.to_dict()) as PrankFight
	copy.shot_done(1, copy.round, CUP, true)
	return copy.player(1).holed


func _test_coop() -> void:
	print("co-op")
	var r := _fight([{"id": 1, "name": "Ann"}, {"id": 2, "name": "Bo"}])
	_check(r.presents_left() == 4 and r.present(_id(3)).state == PrankFight.LANDED, "two golfers get the extra enemy present")
	for k in [0, 1, 2, 3]:
		_putt(r, SAFE, [_id(k)], 1)
		_putt(r, SAFE2, [], 2)
		_next(r)
	_putt(r, SAFE, [], 1)
	_putt(r, SAFE2, [], 2)
	_next(r)
	_putt(r, Vector3(0, 0, -11), [_id(7)], 1)
	_putt(r, CUP, [], 2, true)
	_check(not r.is_finished() and r.player(2).holed, "one ball in: it waits in the cup")
	_next(r)
	_putt(r, CUP, [], 1, true)
	_check(r.is_finished() and r.defeated, "both in: the fight is won")
	# A ball where a present comes down is moved aside.
	var n := _fight(_one())
	for k in [0, 1, 2]:
		_putt(n, SAFE, [_id(k)])
		_next(n)
	var spot: Vector3 = n.present(_id(4)).pos
	_putt(n, spot + Vector3(0.2, 0, 0))
	_next(n)
	var d := CombatRules._flat(n.player(1).pos, spot)
	_check(n.present(_id(4)).state == PrankFight.LANDED and d > 0.7, "a ball on a landing spot is moved aside (%.2f m off)" % d)
	_check(n.player(1).hearts == 3, "unhurt")


func _test_wipe() -> void:
	print("a wipe")
	var r := _fight(_one())
	for k in [0, 1, 2]:
		_putt(r, SAFE, [_id(k)])
		_next(r)
	_putt(r, SAFE)
	_next(r)
	_check(r.wave == 2 and r.enemy(0).alive, "wave 2 with wave 1's snowman still standing")
	r.player(1).hearts = 1
	r.shot_done(1, r.round, SAFE, false, 1, [_id(4)], 1)
	_check(r.player(1).fallen and not r.is_finished(), "everyone down does not end the hole")
	_next(r)
	_check(r.restarts == 1 and r.wave == 1 and r.round > 1, "the whole fight starts again from wave 1")
	_check(r.present(_id(0)).state == PrankFight.LANDED and r.present(_id(1)).state == PrankFight.LANDED
			and r.present(_id(4)).state == PrankFight.WAIT and r.present(_id(7)).state == PrankFight.WAIT, "every present is wrapped again")
	_check(not r.enemy(0).alive and not r.is_live(r.enemy(0)) and not r.is_live(r.enemy(4)), "what came out of them is back inside")
	_check(not r.spots[0].lit and r.spots[0].get("wrapped", false), "the lantern too")
	var p := r.player(1)
	_check(p.hearts == 3 and p.strokes == 0 and not p.fallen and p.pos.distance_to(TEE) < 0.01, "hearts as the hole began, strokes at zero, on the tee")
	_check(r.marks.is_empty() and r.phase == CombatRules.PHASE_PLAYER, "nothing marked, and it is the golfers' turn")


func _test_drag() -> void:
	print("a wave that drags")
	var r := _fight(_one())
	_check(not r.marks.any(func(mk): return int(mk.enemy) == BossFight.BOSS_ID), "no snowball from the pile at first")
	for k in PrankFight.DRAG_ROUNDS:
		_putt(r, Vector3(0, 0, -2))
		_next(r)
	var m: Dictionary = {}
	for mk in r.marks:
		if int(mk.enemy) == BossFight.BOSS_ID:
			m = mk
	_check(r.stage_round == PrankFight.DRAG_ROUNDS + 1 and not m.is_empty(), "past %d rounds the Lads mark a snowball" % PrankFight.DRAG_ROUNDS)
	if not m.is_empty():
		_check((m.center as Vector3).distance_to(r.player(1).pos) < 0.01 and m.get("snow", false), "on the golfer's ball, and it lays snow")
		_check(CombatRules._flat(m.from, PILE) < 0.01, "thrown from the pile")
	_putt(r, Vector3(3, 0, -2))
	r.enemy_phase()
	_check(r.player(1).hearts == 3, "a ball that moved off is not hit")
	r.next_round()
	r.enemy_phase()
	_check(r.player(1).hearts == 2, "a ball that stayed is")


func _test_copy() -> void:
	print("the state a guest gets")
	var r := _fight(_one())
	_putt(r, Vector3(0, 0, -2), [_id(0), _id(1)])
	var c := CombatRules.from_dict(r.to_dict())
	_check(c is PrankFight, "a copy is a prank fight")
	var pc := c as PrankFight
	_check(pc.presents.size() == r.presents.size() and pc.present(_id(0)).state == PrankFight.POPPED
			and pc.present(_id(4)).state == PrankFight.WAIT and pc.waves == 2 and pc.wave == 1, "with every present's state")
	_check(pc.is_live(pc.enemy(0)) and not pc.is_live(pc.enemy(4)), "and which enemies are out")
	_check(str(pc.to_dict()) == str(r.to_dict()), "a copy of the copy is the same")


const SQUARE := "res://holes/yule/ln_18_the_village_square.json"


func _first(pf: PrankFight, holds: String, wave: int, nth := 0) -> Dictionary:
	for pr in pf.presents:
		if String(pr.holds) == holds and int(pr.wave) == wave and String(pr.state) != PrankFight.ABSENT:
			if nth == 0:
				return pr
			nth -= 1
	return {}


## Our ball is put `back` metres from `at` on the side `from` points to, and
## putted at it; waits for our turn to come round again.
func _roll(game: Node, at: Vector3, from: Vector3, back: float, speed: float) -> void:
	var cp: CombatPlay = game.combat
	game.ball.place(at + from.normalized() * back)
	for i in 4:
		await physics_frame
	game.take_putt(-from.normalized(), speed)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 20000:
		await physics_frame
		if cp.rules.is_finished() or (game.can_putt() and cp.rules.phase == CombatRules.PHASE_PLAYER and game.ball.at_rest):
			break
	for i in 4:
		await physics_frame


## The chapter's own square in a real game: the presents are on the floor, a
## rolling ball pops one, a pit's lid holds a ball until its present has
## popped and swallows one after, an enemy steps out of its box, and a wipe
## puts everything back.
func _test_live() -> void:
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = HoleData.load_json(SQUARE)
	root.add_child(game)
	current_scene = game
	for i in 10:
		await physics_frame
	var cp: CombatPlay = game.combat
	var pf := cp.rules as PrankFight
	_check(pf != null and cp.is_sealed() and game.ball.cups.is_empty(), "in play: a PrankFight, and no cup on the square")
	if pf == null:
		game.queue_free()
		return
	_check(cp.boss_flags.all(func(f): return not (f as Node3D).visible), "no flag shows where the cup is hidden")
	var away := 0
	for e in pf.enemies:
		if (cp.cutouts[e.id] as Cutout).is_dormant():
			away += 1
	_check(away == pf.enemies.size() and away > 0, "every enemy is in a box (%d of %d put away)" % [away, pf.enemies.size()])
	_check(cp.doors.values().all(func(d): return not (d as Door).visible), "the Door-Slammer's door is not there yet")
	_check(cp.pickups.values().all(func(k): return not (k as Pickup).visible), "nor the lanterns")
	var down := 0
	var hidden := 0
	for pr in pf.presents:
		var node := cp.presents[int(pr.id)] as PrankPresent
		if node.state == PrankPresent.State.LANDED and node.collision_layer != 0:
			down += 1
		elif node.collision_layer == 0 and not (node.get_node("Model") as Node3D).visible:
			hidden += 1
	_check(down == 6 and down + hidden == pf.presents.size(), "wave 1's six presents are down, the rest out of sight (%d down, %d hidden of %d)" % [down, hidden, pf.presents.size()])
	_check(game.glance_text().contains("wave 1 of 3") and not game.glance_text().contains("Par"), "the HUD counts the wave's presents, with no par")
	var pile: PrankPile = cp.prank.get("pile")
	_check(pile != null and not pile.won, "the heap and its Lads are built")
	var hearts := 40
	cp.referee.rules.players[0].hearts = hearts
	cp.referee.rules.players[0].max_hearts = hearts

	# A pit of a later wave is floor until its present has popped.
	var later := _first(pf, PrankFight.PIT, 2)
	var lid: StaticBody3D = cp.prank.lids.get(int(later.id))
	_check(lid != null and lid.visible, "a later wave's pit is under a lid")
	await _roll(game, later.pos, Vector3(0, 0, 1), 0.6, 1.6)
	pf = cp.rules as PrankFight
	_check(pf.players[0].hearts == hearts and game.ball.global_position.z < (later.pos as Vector3).z - 0.3 and absf(game.ball.global_position.y - HoleBuilder.BALL_RADIUS) < 0.02,
			"a ball rolls over the lid as over any floor (at %s)" % game.ball.global_position.snappedf(0.01))

	# A rolling ball pops a present; this one covered a pit.
	var pit := _first(pf, PrankFight.PIT, 1)
	var node := cp.presents[int(pit.id)] as PrankPresent
	await _roll(game, pit.pos, Vector3(1, 0, 0.4), 1.2, 2.2)
	pf = cp.rules as PrankFight
	lid = cp.prank.lids.get(int(pit.id))
	_check(pf.present(int(pit.id)).state == PrankFight.POPPED and node.state == PrankPresent.State.POPPED, "a ball that touches a present pops it")
	_check(not lid.visible and (lid.get_node("Shape") as CollisionShape3D).disabled and pf.players[0].hearts == hearts, "its pit is open, and popping it cost nothing")
	for from in [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0)]:
		await _roll(game, pit.pos, from, 0.8, 1.3)
		hearts -= 1
		pf = cp.rules as PrankFight
		_check(pf.players[0].hearts == hearts, "a ball rolled in from %s falls in the pit and costs a heart (%d)" % [from, pf.players[0].hearts])

	# An enemy steps out of its box.
	var box := _first(pf, "snowman", 1)
	var obj := int(box.obj)
	await _roll(game, box.pos, Vector3(0.3, 0, 1), 1.2, 2.2)
	pf = cp.rules as PrankFight
	var c := cp.cutouts[obj] as Cutout
	var e: Dictionary = pf.enemies.filter(func(x): return int(x.id) == obj)[0]
	_check(e.alive and not e.get("wrapped", false) and c.visible and not c.is_dormant() and not c.knocked, "a snowman stands where its present popped")

	# A wipe wraps the whole pile up again.
	cp.referee.rules._restart_fight()
	cp.referee.rules.version += 1
	cp.referee._emit()
	for i in 6:
		await physics_frame
	pf = cp.rules as PrankFight
	down = 0
	for pr in pf.presents:
		if (cp.presents[int(pr.id)] as PrankPresent).state == PrankPresent.State.LANDED:
			down += 1
	lid = cp.prank.lids.get(int(pit.id))
	_check(pf.restarts == 1 and down == 6 and lid.visible and not (lid.get_node("Shape") as CollisionShape3D).disabled and c.is_dormant(),
			"the fight starts over: six presents down, the pit covered, the snowman back in his box (%d down)" % down)

	# The cup's present: popping it shows the cup, and holing out wins.
	var cup := _first(pf, PrankFight.CUP, pf.waves)
	var r: PrankFight = cp.referee.rules
	for pr in r.presents:
		if String(pr.state) != PrankFight.ABSENT:
			pr.state = PrankFight.POPPED if int(pr.wave) < r.waves else PrankFight.LANDED
	r.wave = r.waves
	r.version += 1
	cp.referee._emit()
	for i in 6:
		await physics_frame
	_check(cp.is_sealed() and (cp.presents[int(cup.id)] as PrankPresent).state == PrankPresent.State.LANDED, "the last wave is down and the cup still hidden (sealed %s, state %s)" % [cp.is_sealed(), (cp.presents[int(cup.id)] as PrankPresent).state])
	await _roll(game, cup.pos, Vector3(0.2, 0, 1), 1.0, 2.0)
	pf = cp.rules as PrankFight
	_check(pf.cup_open and not cp.is_sealed() and game.ball.cups.size() == 1 and cp.boss_flags.any(func(f): return (f as Node3D).visible),
			"the cup's present pops: the cup is open and its flag is up")
	await _roll(game, pf.cup, Vector3(0.4, 0, 1), 0.4, 1.1)
	pf = cp.rules as PrankFight
	_check(pf.defeated and cp.rules.is_finished() and pile.won, "holing out ends the fight: the Lads are off and the tree's star lights")
	game.queue_free()
	await process_frame


## The chapter's hole 18 is this fight, and its file is sound.
func _test_chapter_hole() -> void:
	var chapter: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://chapters/bonus_longest_night.json"))
	var holes: Array = chapter.get("holes", [])
	_check(holes.size() == 9 and String(holes[8]) == SQUARE, "The Longest Night's last hole is the village square (%s)" % [holes.back() if not holes.is_empty() else null])
	var h := HoleData.load_json(SQUARE)
	_check(h != null and PrankFight.is_prank(h) and HoleValidator.check(h, false).ok, "the square loads and is valid")
	var plan := PrankFight.prank_plan(h)
	_check((plan.warnings as Array).is_empty() and int(plan.waves) == 3, "its plan has three waves and no warnings %s" % [plan.warnings])
	var solo := [0, 0, 0, 0]
	for pr in plan.presents:
		if int((plan.need as Dictionary).get(int(pr.obj), 0)) <= 1:
			solo[int(pr.wave)] += 1
	_check(solo == [0, 6, 8, 5], "a lone golfer meets 6, 8 and 5 presents %s" % [solo])
