extends SceneTree
## Headless smoke test: godot --headless --fixed-fps 90 -s res://tests/test_game.gd
## Loads the real main scene, putts at the cup at a range of speeds and checks
## stroke counting, resting, cup detection and reset.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# The VR script cannot run without a headset, but it must at least compile.
	var vr_script: GDScript = load("res://scripts/vr_player.gd")
	_check(vr_script != null and vr_script.can_instantiate(), "vr_player.gd compiles")

	var holed_speeds: Array[float] = []
	var speeds: Array[float] = [0.8, 1.2, 1.6, 2.0, 2.2, 2.4, 2.6, 2.8, 3.0, 3.4, 4.0]
	for speed in speeds:
		var result := await _putt_once(speed)
		print("speed %.1f m/s -> %s" % [speed, result])
		if result.holed:
			holed_speeds.append(speed)
	_check(holed_speeds.size() > 0, "some straight putt drops in the cup (holed at %s)" % [holed_speeds])

	# Short putt: ball should stop on the green, one stroke, not holed.
	var main := await _fresh_main()
	main.take_putt(Vector3.FORWARD, 0.5)
	_check(not main.take_putt(Vector3.FORWARD, 0.5), "cannot putt while the ball is moving")
	await _wait_rest(main, 15.0)
	_check(main.ball.at_rest and not main.is_holed and main.strokes == 1, "short putt stops on the green after 1 stroke")
	var z: float = main.ball.global_position.z
	_check(z < -0.1 and z > -4.9, "ball stopped partway down the lane (z=%.2f)" % z)
	main.take_putt(Vector3.FORWARD, 0.3)
	_check(main.strokes == 2, "second stroke counted")
	main.reset_hole()
	_check(main.strokes == 0 and main.ball.global_position.distance_to(Vector3(0, GolfBall.RADIUS, 0)) < 0.01, "reset puts ball on tee with 0 strokes")
	main.queue_free()
	await process_frame

	await _test_vr_swing()
	await _test_desktop_swing()

	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _fresh_main() -> Node:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	# Let CSG build its collision mesh and the ball settle.
	for i in 20:
		await physics_frame
	return main


func _putt_once(speed: float) -> Dictionary:
	var main := await _fresh_main()
	var dir: Vector3 = main.hole.cup - main.ball.global_position
	main.take_putt(dir, speed)
	await _wait_rest(main, 20.0)
	var out := {"holed": main.is_holed, "strokes": main.strokes, "end": main.ball.global_position.snapped(Vector3.ONE * 0.01)}
	main.queue_free()
	await process_frame
	return out


func _wait_rest(main: Node, timeout: float) -> void:
	var t := 0.0
	while t < timeout:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if main.is_holed or (main.ball.at_rest and t > 0.2):
			return


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## Drives the VR putter by hand (no headset): sweep the head through the ball.
func _test_vr_swing() -> void:
	var main := await _fresh_main()
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = main
	main.add_child(vr)
	await physics_frame
	await physics_frame
	var hand: Node3D = vr.right
	hand.global_transform = Transform3D.IDENTITY
	var head_offset: Vector3 = vr.head.global_position - hand.global_position
	var ball_pos: Vector3 = main.ball.global_position
	var speed := 1.5
	var start := ball_pos + Vector3(0, 0, 0.25)
	var steps := 40
	for i in steps:
		var p := start + Vector3(0, 0, -speed * i / Engine.physics_ticks_per_second)
		hand.global_position = p - head_offset
		await physics_frame
		if main.strokes > 0:
			break
	_check(main.strokes == 1, "VR putter swing hits the ball (1 stroke)")
	var v: Vector3 = main.ball.linear_velocity
	_check(v.z < -1.0 and absf(v.x) < 0.05, "ball leaves along the swing direction at about swing speed x gain (v=%s)" % v.snapped(Vector3.ONE * 0.01))
	main.queue_free()
	await process_frame


## Desktop: releasing the power meter swings the putter, then hits the ball.
func _test_desktop_swing() -> void:
	var main := await _fresh_main()
	var dp: Node = main.player
	dp.yaw = 0.0
	dp._backswing = 0.15
	dp._swing(0.5)
	for i in 30:
		await physics_frame
	_check(main.strokes == 1, "desktop swing hits the ball once")
	var v: Vector3 = main.ball.linear_velocity
	_check(v.z < -1.0, "desktop putt goes along the aim (v=%s)" % v.snapped(Vector3.ONE * 0.01))
	main.queue_free()
	await process_frame
