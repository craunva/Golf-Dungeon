extends SceneTree
## Cup lip tests: godot --headless --fixed-fps 90 --path . -s res://tests/test_cup.gd
## Checks the outcome map (drop, rattle, lip-out, skim) and plays real putts at
## the test hole's cup from 0.8 m out with different speeds and offsets.

var failures := 0
var main: Node
var cup := Vector3.ZERO


## The viking flag (Casey, 2026-12-20): a stick with a pennant, spearhead
## and bands, the pennant turned to face the tee, nothing the ball can hit.
func _test_flag() -> void:
	var theme := HoleTheme.get_theme("dungeon")
	var cup_at := Vector3(0, 0, -4)
	var f := HoleBuilder.build_flag(cup_at, theme, Vector3(3, 0, -4))
	for n in ["Pole", "Pennant", "Spearhead"]:
		_check(f.get_node_or_null(n) != null, "the flag has its %s" % n.to_lower())
	var face: Vector3 = f.basis.z
	_check(face.is_equal_approx(Vector3.RIGHT), "the pennant faces the tee (%s)" % face)
	_check(f.find_children("*", "CollisionObject3D", true, false).is_empty(), "nothing on the flag collides")
	var tail := HoleBuilder.pennant_point(HoleBuilder.FLAG_LENGTH, HoleBuilder.FLAG_HOIST / 2.0)
	_check(absf(tail.z) < 0.05 and tail.x > 0.25, "the pennant ripples a little, it does not curl (%s)" % tail)
	_check(HoleBuilder.build_flag(cup_at, theme).basis.is_equal_approx(Basis()), "no tee given: unturned")
	f.free()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_outcome_map()
	_test_flag()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await physics_frame
	cup = main.hole.cup
	await _test_slow_putts_drop()
	await _test_rattle()
	await _test_lip_out()
	await _test_skim()
	await _test_no_pull_in()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _test_outcome_map() -> void:
	var cap := BallPhysics.cup_capture_speed(0.0)
	var r := HoleBuilder.CUP_RADIUS
	_check(absf(cap - 2.18) < 0.05, "a ball is caught up to about 2.2 m/s straight through the centre of the Walkabout-size cup (%.2f; a regulation cup is 1.64)" % cap)
	_check(GolfBall.cup_outcome(0.5, 0.0, 0.0)[0] == GolfBall.CupMode.DROP, "slow and centred: clean drop")
	_check(GolfBall.cup_outcome(cap * 0.9, 0.0, 0.0)[0] == GolfBall.CupMode.RATTLE, "just under capture speed: rattles in")
	_check(GolfBall.cup_outcome(cap * 1.2, 0.0, 0.0)[0] == GolfBall.CupMode.LIP_OUT, "just over capture speed: lips out")
	_check(GolfBall.cup_outcome(cap * 2.5, 0.0, 0.0)[0] == GolfBall.CupMode.SKIM, "far too fast: skims over")
	_check(GolfBall.cup_outcome(cap * 0.6, r * 0.9, 1.0)[0] == GolfBall.CupMode.LIP_OUT, "a speed that drops in at the centre lips out near the edge of the hole")
	_check(GolfBall.cup_outcome(0.1, r * 0.99, 1.0)[0] == GolfBall.CupMode.DROP, "a crawling ball over the hole always drops")
	var just: float = GolfBall.cup_outcome(cap * 1.05, 0.0, 1.0)[1]
	var barely: float = GolfBall.cup_outcome(cap * 1.7, 0.0, 1.0)[1]
	_check(just > barely and barely > 0.0, "a ball only just too fast turns furthest round the rim (%.0f vs %.0f deg)" % [rad_to_deg(just), rad_to_deg(barely)])
	_check(GolfBall.cup_outcome(cap * 1.2, 0.01, -1.0)[1] < 0.0, "lip-out turns to the side the ball passed on")


## Putt from 0.8 m out, path `offset` to the right of the cup centre, hit so
## it reaches the cup at about `arrive` m/s. Returns how it went at the cup.
func _putt(offset: float, arrive: float) -> Dictionary:
	var v0 := BallPhysics.speed_for_distance(0.8 + BallPhysics.roll_distance(arrive))
	main.is_holed = false
	main.ball.place(cup + Vector3(offset, 0, 0.8))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, v0)
	var out := {"arrive": -1.0, "leave": Vector3.ZERO, "holed": false, "passed": false, "peak_after": 0.0}
	var t := 0
	while t < 900 and not main.ball.at_rest and not main.is_holed:
		await physics_frame
		t += 1
		var p: Vector3 = main.ball.global_position
		var v: Vector3 = main.ball.linear_velocity
		if out.arrive < 0.0 and p.z < cup.z + HoleBuilder.CUP_RADIUS:
			out.arrive = Vector3(v.x, 0, v.z).length()
		if out.arrive > 0.0:
			out.peak_after = maxf(out.peak_after, Vector3(v.x, 0, v.z).length())
		if not out.passed and Vector2(p.x - cup.x, p.z - cup.z).length() > HoleBuilder.CUP_RADIUS + 0.03 and p.z < cup.z:
			out.passed = true
			out.leave = v
	out.holed = main.is_holed
	return out


func _test_slow_putts_drop() -> void:
	var all_in := true
	var line := ""
	for d in [0.0, 0.015, 0.03, 0.04]:
		for a in [0.4, 0.6]:
			var r := await _putt(d, a)
			line += " (%.3f, %.2f m/s)%s" % [d, r.arrive, "in" if r.holed else "OUT"]
			all_in = all_in and r.holed
	print("slow putts:" + line)
	_check(all_in, "slow putts within 4 cm of the centre always drop")


func _test_rattle() -> void:
	var cap := BallPhysics.cup_capture_speed(0.0)
	var r := await _putt(0.0, cap * 0.85)
	print("rattle: arrives %.2f m/s, holed %s" % [r.arrive, r.holed])
	_check(r.arrive > cap * BallPhysics.CUP_RATTLE_FROM and r.arrive < cap, "test putt arrives in the rattle band (%.2f m/s)" % r.arrive)
	_check(r.holed and not r.passed, "a firm centred putt hits the back of the cup and stays in")


func _test_lip_out() -> void:
	var r := await _putt(0.03, BallPhysics.cup_capture_speed(0.03) * 1.3)
	var turn := rad_to_deg(Vector3.FORWARD.signed_angle_to(Vector3(r.leave.x, 0, r.leave.z), Vector3.UP))
	print("lip-out: arrives %.2f m/s, leaves at %s, turned %.0f deg" % [r.arrive, r.leave.snapped(Vector3.ONE * 0.01), turn])
	_check(not r.holed and r.passed, "a slightly too fast putt lips out")
	_check(turn < -10.0, "it swings round the rim to its own side, the right (%.0f deg)" % turn)
	_check(Vector3(r.leave.x, 0, r.leave.z).length() < r.arrive * 0.8, "and leaves clearly slower")
	_check(r.peak_after <= r.arrive + 0.01, "the cup never speeds the ball up")


func _test_skim() -> void:
	var r := await _putt(0.0, BallPhysics.cup_capture_speed(0.0) * 2.2)
	print("skim: arrives %.2f m/s, leaves at %s, holed later %s" % [r.arrive, r.leave.snapped(Vector3.ONE * 0.01), r.holed])
	_check(r.passed, "a much too fast putt skims over the hole")
	var out := Vector2(r.leave.x, r.leave.z).length()
	# It clips the far rim (2026-12-20): carries on, but clearly slower.
	_check(absf(r.leave.x) < 0.05 and out < r.arrive * 0.85 and out > r.arrive * 0.6, "it carries straight on, clearly slower after clipping the far rim (%.2f of %.2f m/s)" % [out, r.arrive])
	# Harder still it barely notices the cup.
	var fast := await _putt(0.0, BallPhysics.cup_capture_speed(0.0) * 4.0)
	var fast_out := Vector2(fast.leave.x, fast.leave.z).length()
	_check(fast.passed and fast_out > fast.arrive * 0.8, "a very fast ball loses less at the rim (%.2f of %.2f m/s)" % [fast_out, fast.arrive])


## Casey (2026-12-07): only balls that really fall in count. A ball whose
## centre never gets over the hole is not pulled in, however slow.
func _test_no_pull_in() -> void:
	var r := await _putt(HoleBuilder.CUP_RADIUS + 0.008, 0.3)
	print("brushing the lip at 0.3 m/s: holed %s, passed %s" % [r.holed, r.passed])
	_check(not r.holed, "a slow ball brushing the lip with its centre outside the hole rolls past")
	# Resting overhanging the lip (centre 1 cm outside the rim), nudged along it.
	main.is_holed = false
	main.ball.place(cup + Vector3(HoleBuilder.CUP_RADIUS + 0.01, 0, 0))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, 0.05)
	for i in 270:
		await physics_frame
		if main.is_holed:
			break
	_check(not main.is_holed, "a ball hanging over the lip, centre outside, stays out")
	# A ball that never settles is stopped where it rolls (the shot's time limit).
	main.is_holed = false
	main.ball.place(cup + Vector3(0, 0, 0.9))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.BACK, 1.5)
	for i in 10:
		await physics_frame
	var at: Vector3 = main.ball.global_position
	main.ball.halt()
	for i in 5:
		await physics_frame
	_check(main.ball.at_rest and main.ball.global_position.distance_to(at) < 0.02, "halt stops a rolling ball where it is")


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
