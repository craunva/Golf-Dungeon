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
	var speeds: Array[float] = [0.8, 1.6, 2.4, 3.2, 4.0, 4.6, 5.0, 5.4, 5.6, 5.8, 6.0, 6.2, 6.4, 6.6, 7.0, 7.5]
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

	# Reset after holing out must bring the ball back to the tee and keep it there.
	main = await _fresh_main()
	main.take_putt(main.hole.cup - main.ball.global_position, 3.0)
	await _wait_rest(main, 20.0)
	for i in 60:
		await physics_frame
	await process_frame
	main.reset_hole()
	for i in 10:
		await physics_frame
	_check(main.ball.global_position.distance_to(main.hole.tee + Vector3(0, GolfBall.RADIUS, 0)) < 0.01, "reset after holing puts the ball back on the tee and it stays")
	main.queue_free()
	await process_frame

	# Hardest VR hit down the closed test hole: it may bounce around a lot but
	# must never tunnel through a rail or the floor.
	main = await _fresh_main()
	var fell := [false]
	main.ball.fell_out.connect(func(): fell[0] = true)
	main.take_putt(Vector3(0.3, 0, -1), 99.0, BallPhysics.MAX_VR_PUTT_SPEED)
	var top_speed: float = main.ball.linear_velocity.length()
	var low := INF
	for i in 90 * 15:
		await physics_frame
		low = minf(low, main.ball.global_position.y)
		if main.ball.at_rest or main.is_holed:
			break
	_check(is_equal_approx(top_speed, BallPhysics.MAX_VR_PUTT_SPEED), "VR putts are capped at %.1f m/s (got %.2f)" % [BallPhysics.MAX_VR_PUTT_SPEED, top_speed])
	_check(not fell[0] and (low > 0.0 or main.is_holed), "max VR putt stays on the closed test hole (lowest y %.3f)" % low)
	main.queue_free()
	await process_frame

	await _test_vr_swing()
	await _test_shaft_tilt()
	await _test_rigid_putter()
	await _test_vr_orbit()
	_test_face_aim()
	_test_swing_power_curve()
	await _test_vr_closed_face_swing()
	await _test_vr_warp_and_move()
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
	vr.snap_putter()
	await _aim_face(vr, Vector3.FORWARD, 0.0)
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


## The shaft tilt (SHAFT_PITCH_DEG) leans the club back toward the player, and
## the head, its hit box and the floor stretch all follow it.
func _test_shaft_tilt() -> void:
	var main := await _fresh_main()
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = main
	main.add_child(vr)
	await physics_frame
	var hand: Node3D = vr.right
	# Controller pointing straight down, hand 0.8 m over the floor at y = 0.
	hand.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-90)), Vector3(0, 0.8, 0))
	vr.snap_putter()
	var shaft: Vector3 = -vr.putter.global_basis.z
	var fist: Vector3 = -hand.global_basis.z
	var angle := rad_to_deg(shaft.angle_to(fist))
	_check(absf(angle - absf(vr.SHAFT_PITCH_DEG)) < 0.5, "shaft leans %.1f deg off the controller (SHAFT_PITCH_DEG %.1f)" % [angle, vr.SHAFT_PITCH_DEG])
	# Pointing down, the controller's -Y side faces the player: the head leans that way.
	_check(shaft.dot(-hand.global_basis.y) > 0.1, "the tilt leans the head back toward the player")
	vr._floor_under_head = 0.0
	vr._fit_length(1.0 / 90.0)
	var to_head: Vector3 = vr.head.global_position - vr.putter.global_position
	_check(to_head.normalized().dot(-vr.putter.global_basis.z) > 0.999, "the head sits on the end of the tilted shaft")
	var sole: float = vr.head.global_position.y - vr.HEAD_SIZE.z * 0.5
	_check(absf(sole) < 0.002, "the floor stretch puts the tilted club's sole on the floor (sole y %.3f)" % sole)
	# The hit box is where the drawn head is: a ball just in front of the face is touched.
	var hb: Basis = vr.head.global_basis
	var touching: Vector3 = vr.head.global_position + hb.y.normalized() * (vr.HEAD_SIZE.y * 0.5 + GolfBall.RADIUS)
	var clear: Vector3 = touching + hb.y.normalized() * 0.02
	_check(vr.head_sweep_touches(vr.head.global_position, vr.head.global_position, hb, touching), "hit box touches a ball at the tilted head's face")
	_check(not vr.head_sweep_touches(vr.head.global_position, vr.head.global_position, hb, clear), "hit box misses a ball 2 cm off the tilted head's face")
	main.queue_free()
	await process_frame


## The VR putter is one rigid object on the controller (Casey, 2026-12-14):
## whatever the hand does, the shaft and head keep the same place and angle
## relative to the grip; only the length changes. The longer blade's hit box
## reaches its toe.
func _test_rigid_putter() -> void:
	var main := await _fresh_main()
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = main
	main.add_child(vr)
	await physics_frame
	var hand: Node3D = vr.right
	vr.putter_stability = 0.0
	hand.global_transform = Transform3D(vr.global_basis, vr.global_position + Vector3(0, 0.8, -0.2))
	vr.snap_putter()
	var shaft0: Basis = hand.global_basis.inverse() * vr.putter.global_basis
	var head0: Basis = hand.global_basis.inverse() * vr.head.global_basis
	var worst := 0.0
	var off_axis := 0.0
	var lengths := {}
	for pose in [[-30.0, 0.0, 0.0], [-45.0, 35.0, 0.0], [-45.0, -35.0, 20.0], [-60.0, 80.0, -40.0], [-85.0, 10.0, 0.0], [20.0, -50.0, 90.0], [90.0, 0.0, 0.0], [90.0, 120.0, 0.0], [150.0, 30.0, 10.0], [-45.0, 180.0, 0.0]]:
		var b := Basis(Vector3.UP, deg_to_rad(pose[2])) * Basis(Vector3.RIGHT, deg_to_rad(pose[0])) * Basis(Vector3.BACK, deg_to_rad(pose[1]))
		hand.global_transform = Transform3D(vr.global_basis * b, vr.global_position + Vector3(0, 0.8, -0.2))
		for i in 3:
			vr._process(1.0 / 90.0)
		var hb: Basis = hand.global_basis.inverse()
		worst = maxf(worst, rad_to_deg((shaft0.inverse() * (hb * vr.putter.global_basis)).get_rotation_quaternion().get_angle()))
		worst = maxf(worst, rad_to_deg((head0.inverse() * (hb * vr.head.global_basis)).get_rotation_quaternion().get_angle()))
		var length := PutterModel.length_of(vr.putter)
		off_axis = maxf(off_axis, vr.head.position.distance_to(PutterModel.head_position(length)))
		lengths[snappedf(length, 0.01)] = true
	_check(worst < 0.05, "pitched, twisted, turned, pointed up and over: shaft and head never turn against the grip (worst %.3f deg)" % worst)
	_check(off_axis < 0.001 and lengths.size() > 1, "only the length changes: the head stays put on the end of the shaft (%d lengths seen)" % lengths.size())
	var turn := rad_to_deg(Vector3.UP.signed_angle_to(vr.head.basis.y, vr.head.basis.z))
	var lie := rad_to_deg(vr.head.basis.z.angle_to(Vector3.BACK))
	_check(absf(turn - vr.FACE_YAW_DEG) < 0.01 and absf(lie - PutterModel.LIE_DEG) < 0.01, "the shaft leaves the head at %.1f deg (LIE_DEG), the face turned %.1f deg (FACE_YAW_DEG)" % [lie, turn])
	# Either hand: with the shaft leaning by the lie angle the sole is flat, the
	# toe points away from the player and the shaft joins on the heel side.
	for h in [vr.right, vr.left]:
		vr._attach_putter(h)
		h.global_transform = Transform3D(vr.global_basis * Basis(Vector3.RIGHT, deg_to_rad(-90.0 + PutterModel.LIE_DEG - vr.SHAFT_PITCH_DEG)), vr.global_position + Vector3(0, 0.8, -0.2))
		vr.snap_putter()
		var joint: Vector3 = vr.putter.global_transform * Vector3(0, 0, -PutterModel.length_of(vr.putter))
		var away: Vector3 = -vr.global_basis.z
		_check(vr.head.global_basis.z.dot(Vector3.UP) > 0.9999 and (vr.head.global_position - joint).dot(away) > 0.02 and (joint - vr.putter.global_position).dot(away) > 0.1,
				"%s hand, held leaning: sole flat, shaft in the heel side, toe away from the player" % h.tracker)
	vr._attach_putter(vr.right)
	# Twisting the wrist turns the face with it, as a real club would.
	hand.global_transform = Transform3D(vr.global_basis * Basis(Vector3.RIGHT, deg_to_rad(-60.0)), vr.global_position + Vector3(0, 0.8, -0.2))
	vr.snap_putter()
	var f0: Vector3 = vr.head.global_basis.y * Vector3(1, 0, 1)
	hand.global_basis = hand.global_basis * Basis(Vector3.BACK, deg_to_rad(15.0))
	vr.snap_putter()
	var f1: Vector3 = vr.head.global_basis.y * Vector3(1, 0, 1)
	_check(rad_to_deg(f0.angle_to(f1)) > 8.0, "twisting the controller 15 deg turns the face with it (%.1f deg)" % rad_to_deg(f0.angle_to(f1)))
	vr.putter_stability = 0.8
	# The longer blade: a ball in front of the face near the toe is hit.
	var hb2: Basis = vr.head.global_basis
	var toe: Vector3 = vr.head.global_position + hb2.x.normalized() * (vr.HEAD_SIZE.x * 0.5 - 0.003) + hb2.y.normalized() * (vr.HEAD_SIZE.y * 0.5 + GolfBall.RADIUS)
	_check(vr.HEAD_SIZE.x > 0.125 and vr.head_sweep_touches(vr.head.global_position, vr.head.global_position, hb2, toe), "the %.1f cm blade's hit box reaches its toe" % (vr.HEAD_SIZE.x * 100.0))
	main.queue_free()
	await process_frame


## Grip + stick near the ball circles the player around it, keeping distance
## and the ball in front, and never counts as a swing.
func _test_vr_orbit() -> void:
	var main := await _fresh_main()
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = main
	main.add_child(vr)
	await physics_frame
	await physics_frame
	var ball: Vector3 = main.ball.global_position
	vr.move_to_ball()
	await physics_frame
	_check(vr.near_ball(), "standing at the ball after a warp counts as near it")
	_check(vr.orbit_stick() == 0.0, "no grip held: the stick does not circle the ball")
	var cam0: Vector3 = vr.camera.global_position
	var to0 := (ball - cam0) * Vector3(1, 0, 1)
	var look0: Vector3 = -vr.camera.global_basis.z
	var right0: Vector3 = vr.camera.global_basis.x
	var strokes: int = main.strokes
	var y0: float = vr.global_position.y
	for i in 30:
		vr.orbit_ball(deg_to_rad(vr.ORBIT_SPEED_DEG) / Engine.physics_ticks_per_second)
		await physics_frame
	var cam1: Vector3 = vr.camera.global_position
	var to1 := (ball - cam1) * Vector3(1, 0, 1)
	var turned := rad_to_deg(to0.signed_angle_to(to1, Vector3.UP))
	_check(absf(to1.length() - to0.length()) < 0.01, "circling keeps the distance to the ball (%.2f -> %.2f m)" % [to0.length(), to1.length()])
	var want: float = vr.ORBIT_SPEED_DEG * 30.0 / Engine.physics_ticks_per_second
	_check(absf(turned - want) < 1.0, "30 ticks at full stick circle %.0f deg (want %.0f)" % [turned, want])
	_check((cam1 - cam0).dot(right0) > 0.0, "stick right moves the player to their right")
	var look1: Vector3 = -vr.camera.global_basis.z
	_check(absf(rad_to_deg(look0.signed_angle_to(look1, Vector3.UP)) - turned) < 1.0, "the view turns with it, so the ball stays in front")
	_check(main.strokes == strokes and absf(vr.global_position.y - y0) < 0.01, "circling the ball is not a swing and keeps the height")
	main.ball.place(ball + Vector3(0, 0, -3.0))
	_check(not vr.near_ball(), "3 m away is too far to circle the ball")
	main.queue_free()
	await process_frame


## Swing speed to roll-out is even: no swing step makes the distance jump.
func _test_swing_power_curve() -> void:
	var vr: GDScript = load("res://scripts/vr_player.gd")
	var heads := [0.1, 0.2, 0.35, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0]
	var line := ""
	for h in heads:
		var roll := BallPhysics.roll_distance(minf(vr.hit_speed(h), BallPhysics.MAX_VR_PUTT_SPEED))
		line += " %.2f->%.2fm" % [h, roll]
	print("swing -> roll:" + line)
	_check(is_equal_approx(vr.VR_POWER_SCALE, 1.1) and is_equal_approx(vr.hit_speed(1.0), 1.1), "VR: the ball leaves at 1.1 times the head speed (Casey 2026-12-15)")
	var tap := BallPhysics.roll_distance(vr.hit_speed(0.2))
	_check(tap < 0.2, "a tiny 0.2 m/s tap rolls only a few cm (%.2f m)" % tap)
	var soft := BallPhysics.roll_distance(vr.hit_speed(0.5))
	_check(soft > 0.2 and soft < 0.5, "a soft 0.5 m/s swing rolls 0.2-0.5 m (%.2f m)" % soft)
	var full: float = vr.hit_speed(11.4)
	_check(full > 11.5 and full < 12.5, "an 11.4 m/s full slam gives about 12 m/s, the VR cap (%.1f m/s)" % full)
	_check(BallPhysics.roll_distance(vr.hit_speed(1.0)) < 4.0, "a medium 1 m/s swing stays under 4 m")
	# Across the putting range (up to a 2 m/s swing), doubling the swing should
	# much less than quadruple the roll. Above that is slam territory.
	# (The softest taps are the exception: there the felt's constant drag
	# dominates, as in Walkabout, so the roll grows faster.)
	for h in [0.5, 1.0]:
		var r := BallPhysics.roll_distance(vr.hit_speed(h * 2)) / BallPhysics.roll_distance(vr.hit_speed(h))
		_check(r < 3.0, "doubling a %.2f m/s swing multiplies the roll by %.2f (under 3, was 4)" % [h, r])
	_check(vr.hit_speed(4.0) < BallPhysics.MAX_VR_PUTT_SPEED * 0.7, "a hard 4 m/s swing is well short of the VR cap (%.1f m/s)" % vr.hit_speed(4.0))
	_check(vr.hit_speed(11.0) < BallPhysics.MAX_VR_PUTT_SPEED, "an 11 m/s swing is still under the VR cap (%.1f m/s)" % vr.hit_speed(11.0))
	_check(vr.hit_speed(12.0) >= BallPhysics.MAX_VR_PUTT_SPEED, "a 12 m/s slam reaches the VR cap (%.1f m/s)" % vr.hit_speed(12.0))
	_check(vr.hit_speed(2.01) > vr.hit_speed(2.0) and absf(vr.hit_speed(2.001) - vr.hit_speed(1.999)) < 0.01, "the power curve has no step where it turns straight")


## The putter face decides most of where the ball goes.
func _test_face_aim() -> void:
	var vr: GDScript = load("res://scripts/vr_player.gd")
	var w: float = vr.FACE_AIM_WEIGHT
	var path := Vector3.FORWARD
	var face10 := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(10))
	var d: Vector3 = vr.aim_direction(path, face10)
	_check(absf(rad_to_deg(path.signed_angle_to(d, Vector3.UP)) - 10.0 * w) < 0.01, "face 10 deg open: ball starts %.1f deg off the path" % (10.0 * w))
	d = vr.aim_direction(path, -face10)
	_check(absf(rad_to_deg(path.signed_angle_to(d, Vector3.UP)) - 10.0 * w) < 0.01, "back of the blade aims the same way as the front")
	d = vr.aim_direction(path, Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(80)))
	_check(absf(rad_to_deg(path.signed_angle_to(d, Vector3.UP))) <= vr.FACE_AIM_MAX_DEG * w + 0.01, "a face turned way off is capped at %d deg" % vr.FACE_AIM_MAX_DEG)
	d = vr.aim_direction(path, Vector3.DOWN)
	_check(d.is_equal_approx(path), "face pointing at the floor: ball follows the swing")
	d = vr.aim_direction(path + Vector3(0, -0.3, 0), path)
	_check(is_zero_approx(d.y) and is_equal_approx(d.length(), 1.0), "aim stays flat on the ground")


## Turn the putter hand about the head so the face points along `dir`, then
## `extra_deg` more to the left.
func _aim_face(vr: Node, dir: Vector3, extra_deg: float) -> void:
	var hand: Node3D = vr.right
	await physics_frame
	var face: Vector3 = vr.head.global_basis.y
	face.y = 0
	var turn := face.normalized().signed_angle_to(dir, Vector3.UP) + deg_to_rad(extra_deg)
	var pivot: Vector3 = vr.head.global_position
	hand.global_transform = Transform3D(Basis(Vector3.UP, turn) * hand.global_basis, pivot + (hand.global_position - pivot).rotated(Vector3.UP, turn))
	vr.snap_putter()
	await physics_frame


## A square swing with the face turned: the ball follows the face, not the path.
func _test_vr_closed_face_swing() -> void:
	var main := await _fresh_main()
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = main
	main.add_child(vr)
	await physics_frame
	await physics_frame
	var hand: Node3D = vr.right
	hand.global_transform = Transform3D.IDENTITY
	vr.snap_putter()
	await _aim_face(vr, Vector3.FORWARD, 8.0)
	var face: Vector3 = vr.head.global_basis.y
	var head_offset: Vector3 = vr.head.global_position - hand.global_position
	var ball_pos: Vector3 = main.ball.global_position
	var start := ball_pos + Vector3(0, 0, 0.25)
	# Carry the club to the start first, so that move is not taken for a swing.
	hand.global_position = start - head_offset
	vr._cooldown = 0.05
	for i in 3:
		await physics_frame
	for i in 40:
		hand.global_position = start + Vector3(0, 0, -1.5 * i / Engine.physics_ticks_per_second) - head_offset
		await physics_frame
		if main.strokes > 0:
			break
	var v: Vector3 = main.ball.linear_velocity
	var want: Vector3 = vr.aim_direction(Vector3.FORWARD, face)
	var got := Vector3(v.x, 0, v.z).normalized()
	print("closed face swing: face %s, ball %s, expected %s" % [face.snapped(Vector3.ONE * 0.01), got.snapped(Vector3.ONE * 0.01), want.snapped(Vector3.ONE * 0.01)])
	_check(main.strokes == 1 and got.angle_to(want) < deg_to_rad(1.5) and absf(rad_to_deg(got.angle_to(Vector3.FORWARD)) - 8.0 * vr.FACE_AIM_WEIGHT) < 1.5, "turned face sends a straight swing off line, along the face")
	main.queue_free()
	await process_frame


## VR warp, locomotion and putter face, without a headset (the headset and
## hands stay at the origin's centre).
func _test_vr_warp_and_move() -> void:
	var main := await _fresh_main()
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = main
	main.add_child(vr)
	await process_frame
	await physics_frame
	var cup: Vector3 = main.hole.cup

	# Move the ball partway down the lane, then warp: we must land by the ball,
	# not the tee.
	var lie := Vector3(0.3, 0, -2.5)
	main.ball.place(lie)
	vr.move_to_ball()
	var cam: Vector3 = vr.camera.global_position
	var flat_dist := Vector2(cam.x - lie.x, cam.z - lie.z).length()
	_check(absf(flat_dist - vr.WARP_SIDE_OFFSET) < 0.02, "warp lands beside the ball where it lies (%.2f m away)" % flat_dist)
	var look: Vector3 = -vr.camera.global_basis.z
	var to_cup := (cup - lie) * Vector3(1, 0, 1)
	_check(absf(look.normalized().dot(to_cup.normalized())) < 0.05, "warp stands side-on to the line to the cup")
	var to_ball := (lie - cam) * Vector3(1, 0, 1)
	_check(look.dot(to_ball) > 0, "the ball is in front of the player after the warp")
	# Right-handed, the cup should be on the player's left.
	var right_dir: Vector3 = vr.camera.global_basis.x
	_check(right_dir.dot(to_cup) < 0, "the cup is on the player's left")

	# With the default roll the putter face points along the player's left
	# (out of the right palm), i.e. down the line to the cup when the club
	# hangs straight down.
	vr.right.global_basis = vr.global_basis * Basis(Vector3.RIGHT, deg_to_rad(-90 - vr.SHAFT_PITCH_DEG))
	vr.snap_putter()
	var face: Vector3 = vr.face_direction()
	_check(face.dot(-right_dir) > 0.9, "putter face points out of the right palm, toward the cup (face=%s)" % face.snapped(Vector3.ONE * 0.01))

	# Smooth locomotion moves the origin forward and does not swing the club.
	main.ball.place(Vector3(0, 0, 0))
	var before: Vector3 = vr.global_position
	for i in 45:
		vr._move(Vector2(0, 1), 1.0 / Engine.physics_ticks_per_second, vr.right)
		await physics_frame
	var moved: Vector3 = vr.global_position - before
	var expect: float = vr.MOVE_SPEED * 45.0 / Engine.physics_ticks_per_second
	_check(absf(Vector2(moved.x, moved.z).length() - expect) < 0.05, "left stick walks at MOVE_SPEED (%.2f m)" % Vector2(moved.x, moved.z).length())
	_check((moved * Vector3(1, 0, 1)).normalized().dot((look * Vector3(1, 0, 1)).normalized()) > 0.99, "stick forward walks the way the controller points, even pointing down to putt (moved=%s)" % moved.snapped(Vector3.ONE * 0.01))
	_check(absf(vr._head_velocity.length()) < 0.01, "walking does not count as a putter swing")

	# Stability: a held-still hand with tracking jitter gives a calmer head,
	# while a steady swing-speed move is followed closely.
	vr.right.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-75)), Vector3(0, 1, -0.3))
	vr.snap_putter()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var raw_spread := 0.0
	var smooth_spread := 0.0
	var prev_raw: Vector3 = vr.head.global_position
	var prev_smooth: Vector3 = prev_raw
	var base_t: Transform3D = vr.right.transform
	var dt := 1.0 / 90.0
	for i in 90:
		var jitter := Basis.from_euler(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), 0) * deg_to_rad(0.5))
		vr.right.transform = Transform3D(base_t.basis * jitter, base_t.origin)
		var raw: Vector3 = vr.to_global(vr._putter_target() * vr.head.position)
		vr._smooth_putter(dt)
		var sm: Vector3 = vr.head.global_position
		raw_spread += raw.distance_to(prev_raw)
		smooth_spread += sm.distance_to(prev_smooth)
		prev_raw = raw
		prev_smooth = sm
	_check(smooth_spread < raw_spread * 0.25, "putter stability cuts head jitter by at least three quarters (%.3f m -> %.3f m of wobble)" % [raw_spread, smooth_spread])
	vr.right.transform = base_t
	vr.snap_putter()
	var lag := 0.0
	for i in 30:
		vr.right.transform.origin += Vector3(-1.5 * dt, 0, 0)
		vr._smooth_putter(dt)
		var want: Vector3 = vr.to_global(vr._putter_target() * vr.head.position)
		lag = want.distance_to(vr.head.global_position)
	_check(lag < 0.01, "a 1.5 m/s swing is followed within 1 cm (%.4f m)" % lag)
	# A gentle tap putt (0.4 m/s head) must not lag far behind the hand either.
	vr.right.transform = base_t
	vr.snap_putter()
	for i in 45:
		vr.right.transform.origin += Vector3(-0.4 * dt, 0, 0)
		vr._smooth_putter(dt)
		var want2: Vector3 = vr.to_global(vr._putter_target() * vr.head.position)
		lag = want2.distance_to(vr.head.global_position)
	_check(lag < 0.02, "a 0.4 m/s tap is followed within 2 cm (%.4f m)" % lag)

	# Controller pointing: level, down (putting) and tilted all give its heading.
	var s0: GDScript = vr.get_script()
	var yaw := Basis(Vector3.UP, deg_to_rad(40))
	var want := yaw * Vector3.FORWARD
	for pitch in [0.0, -30.0, -88.0, -90.0, 45.0]:
		var f: Vector3 = s0.controller_forward(yaw * Basis(Vector3.RIGHT, deg_to_rad(pitch)))
		_check(f.dot(want) > 0.98, "controller pitched %d deg walks along its heading (%s)" % [pitch, f.snapped(Vector3.ONE * 0.01)])

	# The putter hand walks the way the drawn club points (Casey, 2026-12-20),
	# also with the wrist rolled, when the shaft and the controller's nose part.
	for roll in [0.0, 35.0, -50.0]:
		for pitch in [0.0, -20.0, -60.0, -85.0]:
			vr.right.transform = Transform3D(yaw * Basis(Vector3.RIGHT, deg_to_rad(pitch)) * Basis(Vector3.BACK, deg_to_rad(roll)), Vector3(0.1, 1.0, -0.2))
			vr.snap_putter()
			var shaft: Vector3 = -vr.putter.global_basis.z
			var cf: Vector3 = s0.club_forward(vr.putter.global_basis)
			if Vector2(shaft.x, shaft.z).length() > 0.5:
				shaft.y = 0
				_check(absf(cf.dot(shaft.normalized())) > 0.999, "club rolled %d pitched %d: walks along the shaft (%s vs %s)" % [roll, pitch, cf.snapped(Vector3.ONE * 0.01), shaft.normalized().snapped(Vector3.ONE * 0.01)])
			var heading: Vector3 = vr.global_basis * want
			if roll == 0.0:
				_check(cf.dot(heading) > 0.98, "unrolled club pitched %d walks along the controller's heading (%s)" % [pitch, cf.snapped(Vector3.ONE * 0.01)])
	vr.right.transform = Transform3D(yaw * Basis(Vector3.RIGHT, deg_to_rad(-20)) * Basis(Vector3.BACK, deg_to_rad(40)), Vector3(0.1, 1.0, -0.2))
	vr.snap_putter()
	var shaft_flat: Vector3 = -vr.putter.global_basis.z
	shaft_flat.y = 0
	var p0: Vector3 = vr.global_position
	var was_hand = vr.putter_hand
	vr.putter_hand = vr.right
	vr._move(Vector2(0, 1), 0.5, vr.right)
	var moved2: Vector3 = vr.global_position - p0
	vr.global_position = p0
	vr.putter_hand = was_hand
	_check(moved2.length() > 0.1 and moved2.normalized().dot(shaft_flat.normalized()) > 0.999, "stick forward walks along the rolled club, not the controller nose (%s)" % moved2.snapped(Vector3.ONE * 0.01))

	# Auto length: whatever height the hand is at, the head sits on the floor.
	main.ball.place(Vector3(0, 0, -4))   # keep the ball out of the way
	var floor_y: float = vr.global_position.y
	for hand_h in [0.6, 0.9, 1.2]:
		vr.right.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-65)), Vector3(0.1, hand_h, -0.2))
		vr.snap_putter()
		for i in 3:
			await physics_frame
			vr._fit_length(dt)
		var hy: float = vr.head.global_position.y - vr._floor_under_head
		_check(absf(hy - PutterModel.HEAD_SIZE.z * 0.5) < 0.01, "hand at %.1f m: putter head rests on the floor (head centre %.3f m above the floor at %.3f, club %.2f m)" % [hand_h, hy, vr._floor_under_head - floor_y, vr._length])

	# Hit box matches the blade: a stroke that stops just short of the ball
	# must not hit it, one that reaches it must.
	var vs: GDScript = vr.get_script()
	var hb := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))   # face toward -Z
	var bp := Vector3(0, GolfBall.RADIUS, 0)
	var face_gap := GolfBall.RADIUS + PutterModel.HEAD_SIZE.y * 0.5   # head centre to ball centre at contact
	var hc_y := PutterModel.HEAD_SIZE.z * 0.5
	_check(not vs.head_sweep_touches(Vector3(0, hc_y, 0.2), Vector3(0, hc_y, face_gap + 0.015), hb, bp), "a stroke stopping 1.5 cm short of the ball does not hit it")
	_check(vs.head_sweep_touches(Vector3(0, hc_y, 0.2), Vector3(0, hc_y, face_gap - 0.002), hb, bp), "a stroke reaching the ball hits it")
	_check(vs.head_sweep_touches(Vector3(0, hc_y, 0.2), Vector3(0, hc_y, -0.2), hb, bp), "a fast stroke right through the ball hits it")
	var toe_gap := GolfBall.RADIUS + PutterModel.HEAD_SIZE.x * 0.5
	_check(not vs.head_sweep_touches(Vector3(toe_gap + 0.015, hc_y, 0.2), Vector3(toe_gap + 0.015, hc_y, -0.2), hb, bp), "a stroke passing 1.5 cm beyond the toe misses")
	_check(not vs.head_sweep_touches(Vector3(0, hc_y + 0.08, 0.2), Vector3(0, hc_y + 0.08, -0.2), hb, bp), "a stroke 8 cm above the ball misses")

	# Auto length ignores rails: with the head over a rail it still reaches for
	# the floor, so it cannot stamp down on a ball resting against the rail.
	var walls: Node = main.get_node("Hole/Walls")
	var rail: Vector3 = Vector3.ZERO
	for c in walls.get_children():
		if c is CollisionShape3D:
			rail = c.global_position
			break
	vr.right.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-65)), Vector3(0.1, 0.9, -0.2))
	vr.snap_putter()
	var shift: Vector3 = rail - vr.head.global_position
	vr.global_position += Vector3(shift.x, 0, shift.z)
	vr.snap_putter()
	await physics_frame
	var space: PhysicsDirectSpaceState3D = vr.get_world_3d().direct_space_state
	var any_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(rail + Vector3(0, 1, 0), rail - Vector3(0, 1, 0), 1))
	_check(not any_hit.is_empty() and any_hit.position.y > 0.1, "test setup: the head is over a rail (rail top at %.2f m)" % (any_hit.position.y if not any_hit.is_empty() else -1.0))
	_check(vr._floor_under_head < 0.05, "over a rail the putter reaches for the floor, not the rail top (floor %.3f m)" % vr._floor_under_head)
	vr.global_position -= Vector3(shift.x, 0, shift.z)

	# One-handed: the putter-hand stick walks forward/back and turns sideways.
	var s: GDScript = vr.get_script()
	_check(s.walk_input(Vector2(0.2, 0.9), Vector2.ZERO) == Vector2(0, 0.9), "putter stick forward walks straight ahead, ignoring a little sideways push")
	_check(s.walk_input(Vector2(0.9, 0.3), Vector2.ZERO) == Vector2.ZERO and s.is_turn(Vector2(0.9, 0.3)), "putter stick sideways turns and does not walk")
	_check(s.walk_input(Vector2.ZERO, Vector2(-0.8, 0.1)) == Vector2(-0.8, 0.1), "other stick still walks in any direction")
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

	# Turned well off the Z axis with full power: the aim line (when shown),
	# the putter face and the ball's launch must all agree with the camera aim.
	main = await _fresh_main()
	dp = main.player
	dp.show_aim_line = true
	dp.yaw = 1.0
	dp.charging = true
	dp.power = 1.0
	# process_frame fires before nodes process, so wait two to see an update.
	await process_frame
	await process_frame
	var aim: Vector3 = dp.aim_direction()
	var line_dir: Vector3 = -dp._aim.global_basis.z.normalized()
	_check(line_dir.dot(aim) > 0.9999, "aim line points exactly along the aim (line=%s aim=%s)" % [line_dir.snapped(Vector3.ONE * 0.001), aim.snapped(Vector3.ONE * 0.001)])
	var to_line: Vector3 = dp._aim.global_position - main.ball.global_position
	to_line.y = 0
	_check(to_line.normalized().dot(aim) > 0.9999, "aim line starts at the ball and runs straight out of it")
	var face: Vector3 = dp._putter.global_basis.y.normalized()
	_check(Vector3(face.x, 0, face.z).normalized().dot(aim) > 0.9999, "putter face squares to the aim")
	var cam_fwd: Vector3 = -dp.camera.global_basis.z
	_check(Vector3(cam_fwd.x, 0, cam_fwd.z).normalized().dot(aim) > 0.9999, "camera looks along the aim")
	dp.charging = false
	dp._swing(1.0)
	# A full meter is 12 m/s now, so read the launch before it meets a rail.
	for i in 30:
		await physics_frame
		if main.strokes > 0:
			break
	await physics_frame
	v = main.ball.linear_velocity
	_check(Vector3(v.x, 0, v.z).normalized().dot(aim) > 0.9999, "turned putt launches along the aim (v=%s)" % v.snapped(Vector3.ONE * 0.01))
	dp.show_aim_line = false
	main.queue_free()
	await process_frame

	# Aim line is hidden unless the player turns it on.
	main = await _fresh_main()
	dp = main.player
	if not FileAccess.file_exists(dp.settings_path):
		await process_frame
		_check(not dp._aim.visible, "aim line is hidden by default")
	main.queue_free()
	await process_frame
