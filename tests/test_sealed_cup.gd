extends SceneTree
## Sealed cups and co-op combat scaling (Casey, 2026-12-13):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_sealed_cup.gd
## A "defeat all monsters" hole keeps its cup sealed until every enemy is
## knocked over (rules, the builder's seal, real play in main.tscn), and a
## bigger party gets more and tougher combat. The generator's profiles are in
## test_gen_profiles (a content suite: slow).

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_coop_plan()
	_test_sealed_rules()
	await _test_sealed_live()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_coop_plan() -> void:
	var tot := [{"focus": 0, "enemies": 0}, {"focus": 0, "enemies": 0}]
	for k in 2:
		var rng := RandomNumberGenerator.new()
		rng.seed = 77
		for i in 600:
			var plan := HoleGenerator.combat_plan(0.6, rng, {}, 1 if k == 0 else 2)
			tot[k].enemies += plan.kinds.size()
			if plan.focus:
				tot[k].focus += 1
	_check(tot[1].focus > tot[0].focus * 1.15 and tot[1].enemies > tot[0].enemies * 1.25,
			"two golfers: more combat holes (%d vs %d) and more enemies (%d vs %d)" % [tot[1].focus, tot[0].focus, tot[1].enemies, tot[0].enemies])
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 5
	var most := 0
	for i in 300:
		var plan := HoleGenerator.combat_plan(1.0, rng2, {"focus": 20.0}, 4)
		most = maxi(most, plan.kinds.size())
	_check(most <= HoleGenerator.MAX_ENEMIES and most >= 6, "a big party's combat hole stays within MAX_ENEMIES (%d)" % most)
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 5
	var none := 0
	for i in 300:
		if HoleGenerator.combat_plan(0.9, rng3, {"focus": 0.0, "enemies": 0.0}).kinds.is_empty():
			none += 1
	_check(none == 300, "a profile can turn enemies off")


func _test_sealed_rules() -> void:
	var r := CombatRules.new()
	r.setup([{"id": 1, "name": "A"}], Vector3.ZERO, Vector3(0, 0, -6), 3,
			[{"id": 2, "kind": CombatRules.SLIME, "pos": Vector3(1, 0, -3)}, {"id": 3, "kind": CombatRules.SLIME, "pos": Vector3(-1, 0, -3)}],
			3, CombatRules.Clear.SEALED)
	r.start()
	_check(r.cup_sealed(), "a sealed hole starts with the cup shut")
	r.shot_done(1, 1, Vector3(0, 0, -6), true, 0, [2])
	_check(not r.player(1).holed and not r.is_finished() and r.cup_sealed(), "a ball reported in the cup while sealed does not count")
	r.enemy_phase()
	r.next_round()
	r.shot_done(1, 2, Vector3(-1, 0, -3.2), false, 0, [3])
	_check(not r.cup_sealed() and not r.is_finished() and r.news.any(func(n): return n.contains("seal breaks")),
			"knocking the last enemy over breaks the seal, the hole goes on")
	r.enemy_phase()
	r.next_round()
	r.shot_done(1, 3, Vector3(0, 0, -6), true)
	_check(r.player(1).holed and r.is_finished(), "then holing out clears it")
	var back := CombatRules.from_dict(r.to_dict())
	_check(back.clear == CombatRules.Clear.SEALED, "the clear mode survives the co-op copy")
	var h := HoleData.load_json("res://holes/test_hole.json")
	h.clear = "sealed"
	var h2 := HoleData.from_dict(JSON.parse_string(JSON.stringify(h.to_dict())))
	_check(h2.clear == "sealed" and h2.load_warnings.is_empty(), "sealed saves and loads (hole format v%d)" % HoleData.VERSION)
	_check(CombatRules.clear_from_hole(h2) == CombatRules.Clear.HOLE_OUT, "a sealed hole with no enemies plays as hole out (it could never open)")


func _sealed_hole() -> HoleData:
	var h := HoleData.load_json("res://holes/test_hole.json")
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.SLIME, "pos": Vector3(0.6, 0, -4.8), "r": 0}))
	h.clear = "sealed"
	return h


func _test_sealed_live() -> void:
	var holder := Node3D.new()
	var built := HoleBuilder.build(_sealed_hole(), holder, null, {"merge": false})
	var seals: Array = built.get("seals", [])
	_check(seals.size() == 1 and absf((seals[0] as Node3D).position.y - (built.cups[0] as Vector3).y) < 1e-4,
			"the builder lays a seal on the cup, flush with the floor")
	holder.free()
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = _sealed_hole()
	root.add_child(game)
	current_scene = game
	for i in 5:
		await physics_frame
	var cp: CombatPlay = game.combat
	_check(cp.is_sealed() and game.ball.cups.is_empty(), "in play the cup starts sealed: the ball has no cup to drop into")
	_check(game.glance_text().contains("Cup sealed"), "the HUD says so")
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(6.6))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 15000 and not (game.ball.at_rest and not cp.is_shooting()):
		await physics_frame
	var p: Vector3 = game.ball.global_position
	_check(not game.is_holed and p.y > -0.01, "a putt over the sealed cup rolls across it (rests at %s)" % p)
	var c: Cutout = cp.cutouts.values()[0]
	c.knock_down(c.global_position + Vector3(0, 0, 0.5))
	for i in 3:
		await physics_frame
	_check(not cp.is_sealed() and game.ball.cups.size() == 1, "the last enemy down breaks the seal: the cup is back")
	for i in 90:
		await physics_frame
	var seal := cp.seals[0] as Node3D
	_check(not seal.visible and (seal.get_node("Shape") as CollisionShape3D).disabled, "the seal shrank away and lets balls through")
	game.queue_free()
	await process_frame
