extends SceneTree
## Cup lip tests: godot --headless --fixed-fps 90 --path . -s res://tests/test_cup.gd
## Checks the outcome map (drop, rattle, lip-out, skim) and plays real putts at
## the test hole's cup from 0.8 m out with different speeds and offsets.

var failures := 0
var main: Node
var cup := Vector3.ZERO


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_outcome_map()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await physics_frame
	cup = main.hole.cup
	await _test_slow_putts_drop()
	await _test_rattle()
	await _test_lip_out()
	await _test_skim()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _test_outcome_map() -> void:
	var cap := BallPhysics.CUP_CAPTURE_SPEED
	var r := HoleBuilder.CUP_RADIUS
	_check(GolfBall.cup_outcome(0.5, 0.0, 0.0)[0] == GolfBall.CupMode.DROP, "slow and centred: clean drop")
	_check(GolfBall.cup_outcome(cap * 0.9, 0.0, 0.0)[0] == GolfBall.CupMode.RATTLE, "just under capture speed: rattles in")
	_check(GolfBall.cup_outcome(cap * 1.2, 0.0, 0.0)[0] == GolfBall.CupMode.LIP_OUT, "just over capture speed: lips out")
	_check(GolfBall.cup_outcome(cap * 2.5, 0.0, 0.0)[0] == GolfBall.CupMode.SKIM, "far too fast: skims over")
	_check(GolfBall.cup_outcome(cap * 0.8, r * 0.9, 1.0)[0] == GolfBall.CupMode.LIP_OUT, "a speed that rattles in at the centre near the edge of the hole: lips out")
	_check(GolfBall.cup_outcome(0.1, r * 0.99, 1.0)[0] == GolfBall.CupMode.DROP, "a crawling ball over the hole always drops")
	var just: float = GolfBall.cup_outcome(cap * 1.05, 0.0, 1.0)[1]
	var barely: float = GolfBall.cup_outcome(cap * 1.7, 0.0, 1.0)[1]
	_check(just > barely and barely > 0.0, "a ball only just too fast turns furthest round the rim (%.0f vs %.0f deg)" % [rad_to_deg(just), rad_to_deg(barely)])
	_check(GolfBall.cup_outcome(cap * 1.2, 0.01, -1.0)[1] < 0.0, "lip-out turns to the side the ball passed on")


## Putt from 0.8 m out at `v0`, path `offset` to the right of the cup centre.
## Returns how it went at the cup.
func _putt(offset: float, v0: float) -> Dictionary:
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
		for v0 in [1.3, 1.6, 2.0]:
			var r := await _putt(d, v0)
			line += " (%.3f, %.2f m/s)%s" % [d, r.arrive, "in" if r.holed else "OUT"]
			all_in = all_in and r.holed
	print("slow putts:" + line)
	_check(all_in, "slow and medium putts within 4 cm of the centre always drop")


func _test_rattle() -> void:
	var r := await _putt(0.0, 2.3)
	print("rattle: arrives %.2f m/s, holed %s" % [r.arrive, r.holed])
	var cap := BallPhysics.CUP_CAPTURE_SPEED
	_check(r.arrive > cap * BallPhysics.CUP_RATTLE_FROM and r.arrive < cap, "test putt arrives in the rattle band (%.2f m/s)" % r.arrive)
	_check(r.holed and not r.passed, "a firm centred putt hits the back of the cup and stays in")


func _test_lip_out() -> void:
	var r := await _putt(0.03, 2.9)
	var turn := rad_to_deg(Vector3.FORWARD.signed_angle_to(Vector3(r.leave.x, 0, r.leave.z), Vector3.UP))
	print("lip-out: arrives %.2f m/s, leaves at %s, turned %.0f deg" % [r.arrive, r.leave.snapped(Vector3.ONE * 0.01), turn])
	_check(not r.holed and r.passed, "a slightly too fast putt lips out")
	_check(turn < -10.0, "it swings round the rim to its own side, the right (%.0f deg)" % turn)
	_check(Vector3(r.leave.x, 0, r.leave.z).length() < r.arrive * 0.8, "and leaves clearly slower")
	_check(r.peak_after <= r.arrive + 0.01, "the cup never speeds the ball up")


func _test_skim() -> void:
	var r := await _putt(0.0, 4.6)
	print("skim: arrives %.2f m/s, leaves at %s, holed later %s" % [r.arrive, r.leave.snapped(Vector3.ONE * 0.01), r.holed])
	_check(r.passed, "a much too fast putt skims over the hole")
	_check(absf(r.leave.x) < 0.05 and r.leave.z < -r.arrive * 0.8, "it carries straight on, a little slower")


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
