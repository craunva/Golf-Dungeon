extends SceneTree
## Slow combat tests (full suite only): the generator deciding enemies by
## campaign progress, on real generated holes.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_combat_gen.gd

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_generator_combat()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_generator_combat() -> void:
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
	var with := 0
	var focused: HoleData = null
	for s in 12:
		var h := HoleGenerator.generate(3, 400 + s, HoleGenerator.DEFAULT_ATTEMPTS, 1.0)
		if h == null:
			continue
		var n := CombatRules.enemies_from_hole(h).size()
		if n > 0:
			with += 1
		if h.get_meta("generator").combat_focus and focused == null:
			focused = h
		if h.get_meta("generator").enemies != n:
			with = -100
	_check(with >= 6, "late-campaign generated holes carry their enemies as objects (%d of 12)" % with)
	_check(focused != null and focused.clear == "either" and CombatRules.enemies_from_hole(focused).size() >= 2,
			"a combat-focused hole has several enemies and can be cleared by knocking them all over")
	var early := 0
	for s in 6:
		var h := HoleGenerator.generate(1, 500 + s, HoleGenerator.DEFAULT_ATTEMPTS, 0.0)
		if h and CombatRules.enemies_from_hole(h).size() <= 1:
			early += 1
	_check(early == 6, "first-hole generated holes have at most one enemy")


