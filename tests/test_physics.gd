extends SceneTree
## Ball physics tests: godot --headless --fixed-fps 90 --path . -s res://tests/test_physics.gd
## Builds a flat felt floor and a rail from the same materials the hole
## builder uses (BallPhysics), then checks roll-out distance and wall rebounds.

var failures := 0
var _wall_x := 1.0   # inner face of the test rail


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var spec: float = ProjectSettings.get_setting("physics/jolt_physics_3d/simulation/speculative_contact_distance")
	_check(is_equal_approx(spec, BallPhysics.JOLT_SPECULATIVE_DISTANCE), "Jolt speculative contact distance is %.3f m (project.godot matches BallPhysics)" % spec)
	var threshold: float = ProjectSettings.get_setting("physics/jolt_physics_3d/simulation/bounce_velocity_threshold")
	_check(is_equal_approx(threshold, BallPhysics.JOLT_BOUNCE_THRESHOLD),
		"Jolt bounce threshold is %.2f m/s (project.godot matches BallPhysics)" % threshold)

	_static_box(Vector3(40, 0.2, 40), Vector3(0, -0.1, 0), BallPhysics.floor_material())
	var t := HoleBuilder.WALL_THICKNESS
	_static_box(Vector3(t, HoleBuilder.WALL_HEIGHT, 40), Vector3(_wall_x + t / 2, HoleBuilder.WALL_HEIGHT / 2, 0), BallPhysics.wall_material())
	for i in 5:
		await physics_frame

	await _test_roll_distance()
	await _test_head_on_rebounds()
	await _test_angled_rebounds()
	await _test_rest_against_wall()
	await _test_same_roll_every_stroke()

	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


## Roll-out on flat felt is close to BallPhysics.roll_distance(), a bit short of it
## because of the slow-speed brake, and the ball always comes to rest.
func _test_roll_distance() -> void:
	for speed in [0.5, 1.0, 2.0, 3.0, BallPhysics.MAX_PUTT_SPEED]:
		var ball := await _new_ball(Vector3(-15, 0, 0))
		ball.putt(Vector3(0, 0, -1), speed)
		var steps := await _wait_rest(ball, 20.0)
		var dist: float = -ball.global_position.z
		var want: float = BallPhysics.roll_distance(speed)
		print("roll %.1f m/s -> %.2f m (formula %.2f m) in %.1f s" % [speed, dist, want, steps / 90.0])
		_check(ball.at_rest, "ball putted at %.1f m/s comes to rest" % speed)
		_check(dist > want * 0.85 and dist < want * 1.02,
			"%.1f m/s rolls %.2f m, within 85-102%% of %.2f m" % [speed, dist, want])
		ball.queue_free()
	# Speed only ever goes down on flat felt.
	var b := await _new_ball(Vector3(-15, 0, 0))
	b.putt(Vector3(0, 0, -1), 2.0)
	var last := 2.0
	var grew := false
	while not b.at_rest:
		await physics_frame
		var s := b.linear_velocity.length()
		if s > last + 0.002:
			grew = true
		last = s
	_check(not grew, "speed never increases while rolling on flat felt")
	b.queue_free()
	await _test_soft_stop()
	await _test_gravity()


## The ball falls with GRAVITY (80% of real, Casey 2026-12-03): a 0.5 m drop
## takes sqrt(2h / g).
func _test_gravity() -> void:
	var b := await _new_ball(Vector3(-15, 0.5, 5))
	b.putt(Vector3.RIGHT, 0.05)
	var t := 0.0
	while b.global_position.y > GolfBall.RADIUS + 0.003 and t < 2.0:
		await physics_frame
		t += 1.0 / 90.0
	var want := sqrt(2.0 * 0.5 / BallPhysics.GRAVITY)
	print("gravity: 0.5 m drop took %.3f s (%.3f s at %.2f m/s^2, %.3f s at real gravity)" % [t, want, BallPhysics.GRAVITY, sqrt(1.0 / 9.8)])
	_check(absf(t - want) < 0.03, "the ball falls with the game's gravity (%.3f s, expected %.3f s)" % [t, want])
	b.queue_free()


## The ball eases to a stop (no sudden jump in braking) and can be hit again
## soon after.
func _test_soft_stop() -> void:
	var b := await _new_ball(Vector3(-15, 0, 0))
	b.putt(Vector3(0, 0, -1), 1.0)
	var prev_speed := 1.0
	var prev_decel := -1.0
	var max_jump := 0.0
	var still_t := -1.0
	var t := 0.0
	while not b.at_rest and t < 10.0:
		await physics_frame
		t += 1.0 / 90.0
		var s := b.linear_velocity.length()
		var decel := (prev_speed - s) * 90.0
		# Skip the last frame or two: the ball has less speed left than one
		# frame of braking would take.
		if prev_decel >= 0.0 and s > 0.01:
			max_jump = maxf(max_jump, absf(decel - prev_decel))
		prev_decel = decel
		prev_speed = s
		if still_t < 0.0 and s < GolfBall.REST_SPEED:
			still_t = t
	print("soft stop: biggest frame-to-frame change in braking %.2f m/s^2, ready %.2f s after going still" % [max_jump, t - still_t])
	_check(max_jump < 0.3, "braking eases in, no sudden jolt (%.2f m/s^2 per frame)" % max_jump)
	_check(b.at_rest and t - still_t <= BallPhysics.REST_TIME + 0.03, "ball can be hit again %.2f s after it goes still" % (t - still_t))
	b.queue_free()


## Straight into the rail: the ball always comes back, slower than it went in,
## at every speed from a gentle tap to a full putt.
func _test_head_on_rebounds() -> void:
	for speed in [0.15, 0.3, 0.6, 1.0, 1.5, 2.5, 3.5, 6.0, BallPhysics.MAX_VR_PUTT_SPEED]:
		var r := await _shoot_at_wall(speed, 0.0)
		print("head-on %.2f m/s -> back %.2f m/s (ratio %.2f, peak %.2f, hop %.1f mm)" % [speed, r.out_speed, r.out_speed / r.in_speed, r.peak, r.hop * 1000])
		_check(r.reflected, "%.2f m/s head-on: ball bounces back off the rail" % speed)
		_check(r.out_speed < r.in_speed, "%.2f m/s head-on: comes back slower (%.2f < %.2f)" % [speed, r.out_speed, r.in_speed])
		# Very slow taps hit the slow-speed brake straight away, so only check
		# how much comes back once the ball is properly rolling.
		_check(r.in_speed < 0.25 or r.out_speed > r.in_speed * 0.5, "%.2f m/s head-on: keeps some energy (%.2f > 50%% of %.2f)" % [speed, r.out_speed, r.in_speed])
		_check(r.peak <= speed + 0.005, "%.2f m/s head-on: never faster than the putt (peak %.3f)" % [speed, r.peak])
		_check(r.hop < 0.01, "%.2f m/s head-on: stays on the felt (hop %.1f mm)" % [speed, r.hop * 1000])


## At an angle: the speed across the rail flips and drops, the speed along it
## is mostly kept, and the total is always lower than before the hit.
func _test_angled_rebounds() -> void:
	for angle in [30.0, 60.0, 75.0]:
		for speed in [0.3, 1.0, 2.5]:
			var r := await _shoot_at_wall(speed, angle)
			print("%2d deg %.1f m/s -> across %.2f -> %.2f, along %.2f -> %.2f, total %.2f -> %.2f" % [
				angle, speed, r.in_vel.x, r.out_vel.x, r.in_vel.z, r.out_vel.z, r.in_speed, r.out_speed])
			_check(r.reflected, "%d deg %.1f m/s: ball comes off the rail" % [angle, speed])
			_check(r.out_speed < r.in_speed, "%d deg %.1f m/s: slower after the rail (%.2f < %.2f)" % [angle, speed, r.out_speed, r.in_speed])
			_check(r.peak <= speed + 0.005, "%d deg %.1f m/s: never faster than the putt (peak %.3f)" % [angle, speed, r.peak])
			_check(r.out_vel.z < r.in_vel.z * 0.7, "%d deg %.1f m/s: keeps going along the rail (%.2f)" % [angle, speed, r.out_vel.z])


## A ball that dies against the rail settles there instead of buzzing.
func _test_rest_against_wall() -> void:
	var ball := await _new_ball(Vector3(_wall_x - 0.15, 0, 0))
	ball.putt(Vector3.RIGHT, 0.6)
	await _wait_rest(ball, 10.0)
	_check(ball.at_rest, "ball tapped into the rail comes to rest")
	ball.queue_free()


## On the real hole floor, the same putt rolls the same distance on stroke 30
## as on stroke 1. Jolt used to let the resting ball sink a little more each
## roll, so it dragged harder every stroke.
func _test_same_roll_every_stroke() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await physics_frame
	var dir := Vector3.FORWARD
	var first := 0.0
	var last := 0.0
	for n in 30:
		var p0: Vector3 = main.ball.global_position
		main.ball.putt(dir, 1.5)
		await _wait_rest(main.ball, 10.0)
		last = p0.distance_to(main.ball.global_position)
		if n == 0:
			first = last
		dir = -dir
	print("stroke 1 rolled %.3f m, stroke 30 rolled %.3f m" % [first, last])
	_check(absf(last - first) < first * 0.02, "30th stroke rolls as far as the first (%.3f vs %.3f m)" % [last, first])
	main.queue_free()
	await process_frame


func _shoot_at_wall(speed: float, angle_deg: float) -> Dictionary:
	# Start close to the rail so rolling resistance barely touches the approach.
	var start := Vector3(_wall_x - 0.005 - GolfBall.RADIUS, 0, 0)
	var a := deg_to_rad(angle_deg)
	var dir := Vector3(cos(a), 0, -sin(a))
	var ball := await _new_ball(start)
	ball.putt(dir, speed, BallPhysics.MAX_VR_PUTT_SPEED)
	var out := {"reflected": false, "in_vel": Vector3.ZERO, "out_vel": Vector3.ZERO, "in_speed": 0.0, "out_speed": 0.0, "peak": 0.0, "hop": 0.0}
	var prev := ball.linear_velocity
	var after := -1
	for i in 400:
		await physics_frame
		var v := ball.linear_velocity
		out.peak = maxf(out.peak, v.length())
		out.hop = maxf(out.hop, ball.global_position.y - GolfBall.RADIUS)
		if after < 0 and v.x < -0.001 and prev.x > 0.0:
			out.in_vel = prev
			out.in_speed = prev.length()
			after = 1
		elif after > 0:
			after -= 1
			if after == 0:
				out.out_vel = v
				out.out_speed = v.length()
				out.reflected = v.x < 0.0
				break
		if ball.at_rest:
			break
		prev = v
	ball.queue_free()
	await physics_frame
	return out


func _new_ball(at: Vector3) -> GolfBall:
	var ball := GolfBall.new()
	ball.out_of_bounds_y = -5.0
	root.add_child(ball)
	ball.place(at)
	for i in 5:
		await physics_frame
	return ball


func _wait_rest(ball: GolfBall, timeout: float) -> int:
	var steps := 0
	while not ball.at_rest and steps < int(timeout * 90):
		await physics_frame
		steps += 1
	return steps


func _static_box(size: Vector3, pos: Vector3, mat: PhysicsMaterial) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.physics_material_override = mat
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	body.position = pos
	root.add_child(body)
	return body


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
