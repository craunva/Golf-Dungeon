extends SceneTree
## Physics Lab hole tests: godot --headless --fixed-fps 90 --path . -s res://tests/test_lab.gd
## The curved rails (grinding), the kicker (jumping) and the round pillars.

var failures := 0
var main: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var h := HoleData.load_json("res://holes/physics_lab.json")
	var report := HoleValidator.check(h)
	_check(h != null and report.ok and report.warnings.is_empty(), "Physics Lab loads and validates with no warnings")
	var listed: Array = (load("res://scripts/hole_menu.gd") as GDScript).list_holes()
	_check(listed.any(func(e): return e.hole.hole_name == "Physics Lab"), "Physics Lab is in the hole picker")
	main = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/physics_lab.json"
	root.add_child(main)
	for i in 20:
		await physics_frame
	await _test_grind()
	await _test_kicker_jump()
	await _test_kicker_fast()
	await _test_landing_bounce()
	await _test_kicker_too_slow()
	await _test_pillar()
	await _test_no_bounce_rolling_off_ramp()
	await _test_bounce_lab()
	await _test_pit_no_escape()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _floor_gap(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN * 2)
	q.collision_mask = 1
	q.exclude = [main.ball.get_rid()]
	var hit: Dictionary = main.ball.get_world_3d().direct_space_state.intersect_ray(q)
	return INF if hit.is_empty() else p.y - hit.position.y - GolfBall.RADIUS


## Roll along the west rail into the first curve: the ball should ride round
## the quarter circle smoothly (no snag where facets meet, no hop) and leave
## heading east.
func _test_grind() -> void:
	var centre := Vector3(1.0, 0, -5.0)   # inner corner of the curve tile at (0, -3)
	var r_face := TileCatalog.CELL - HoleBuilder.WALL_THICKNESS
	for speed in [1.5, 3.0]:
		main.ball.place(Vector3(-r_face + 1.0 + GolfBall.RADIUS + 0.003, 0, -4.4))
		for i in 4:
			await physics_frame
		main.ball.putt(Vector3.FORWARD, speed)
		var worst_drop := 0.0
		var hop := 0.0
		var on_arc := 0
		var closest := INF
		var prev: float = speed
		for i in 240:
			await physics_frame
			var p: Vector3 = main.ball.global_position
			var s: float = main.ball.linear_velocity.length()
			var rel := Vector2(p.x - centre.x, p.z - centre.z)
			if rel.x < 0.0 and rel.y < 0.0:   # inside the curve's quarter
				on_arc += 1
				closest = minf(closest, r_face - rel.length())
				worst_drop = maxf(worst_drop, prev - s)
				hop = maxf(hop, _floor_gap(p))
			prev = s
			if p.x > 1.2 or main.ball.at_rest:
				break
		var v: Vector3 = main.ball.linear_velocity
		var heading := rad_to_deg(Vector3.RIGHT.angle_to(Vector3(v.x, 0, v.z)))
		print("grind %.1f m/s: %d frames on the curve, worst one-frame speed drop %.3f m/s, hop %.1f mm, closest to rail face %.1f mm, leaves %.0f deg off east" % [speed, on_arc, worst_drop, hop * 1000, closest * 1000, heading])
		_check(on_arc > 10, "%.1f m/s: ball rides round the curve" % speed)
		_check(worst_drop < 0.05, "%.1f m/s: no snag on the curve (worst one-frame drop %.3f m/s)" % [speed, worst_drop])
		_check(hop < 0.003, "%.1f m/s: stays on the felt round the curve (%.1f mm)" % [speed, hop * 1000])
		_check(closest > GolfBall.RADIUS - 0.004, "%.1f m/s: never sinks into the rail (%.1f mm from the face)" % [speed, closest * 1000])
		_check(heading < 20.0, "%.1f m/s: comes out heading east (%.0f deg off)" % [speed, heading])


## A firm putt up the kicker leaves it in the air and lands further down.
func _test_kicker_jump() -> void:
	main.ball.place(Vector3(0, 0, 0))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, BallPhysics.speed_for_distance(5.6))
	var air := 0.0
	var top := 0.0
	var land_z := INF
	var airborne := false
	for i in 300:
		await physics_frame
		var p: Vector3 = main.ball.global_position
		var gap := _floor_gap(p)
		top = maxf(top, p.y - GolfBall.RADIUS)
		# Off the back of the kicker (z < -2.03) and clear of the floor.
		if p.z < -2.03 and gap > 0.01:
			airborne = true
			air += 1.0 / 90.0
		elif airborne and land_z == INF and gap < 0.003:
			land_z = p.z
		if main.ball.at_rest:
			break
	print("kicker 3.5 m/s: %.2f s in the air, top %.2f m above the floor, lands at z=%.2f" % [air, top, land_z])
	_check(airborne and air > 0.1, "a firm putt jumps off the kicker (%.2f s in the air)" % air)
	_check(land_z < -2.4, "and lands well past it (z=%.2f)" % land_z)
	# A ball leaving an 18 degree, 15 cm lip at speed v rises at most
	# (v sin a)^2 / 2g above it. Any higher and the physics added energy.
	var a := atan(0.15 / 0.45)
	_check(top < 0.15 + pow(3.5 * sin(a), 2) / (2.0 * BallPhysics.GRAVITY) + 0.01, "no higher than real physics allows (%.2f m)" % top)


## Fast hits off the kicker fly like a ball leaving an 18 degree lip, never
## steeper. Jolt's contact prediction used to treat the lip edge as a wall and
## kick 4-6 m/s balls almost straight up (0.6-1.1 m high, Casey 2026-12-03).
func _test_kicker_fast() -> void:
	var a := atan(0.15 / 0.45)
	for speed in [4.0, 6.0, 8.0]:
		main.ball.place(Vector3(0, 0, -0.9))
		for i in 4:
			await physics_frame
		main.ball.putt(Vector3.FORWARD, speed, 20.0)
		var top := 0.0
		for i in 90:
			await physics_frame
			top = maxf(top, main.ball.global_position.y - GolfBall.RADIUS)
		var limit := 0.15 + pow(speed * sin(a), 2) / (2.0 * BallPhysics.GRAVITY)
		_check(top < limit + 0.03, "%.0f m/s off the kicker rises no higher than the 18 degree lip allows (%.2f m, limit %.2f m)" % [speed, top, limit])


## After the jump the ball bounces a little on landing, then rolls on.
func _test_landing_bounce() -> void:
	main.ball.place(Vector3(0, 0, 0))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, BallPhysics.speed_for_distance(5.6))
	var flying := false
	var landed := false
	var bounces: Array[float] = []
	var peak := 0.0
	var prev_vy := 0.0
	for i in 400:
		await physics_frame
		var p: Vector3 = main.ball.global_position
		var vy: float = main.ball.linear_velocity.y
		if p.z < -2.03 and _floor_gap(p) > 0.01:
			flying = true
		if flying and not landed and _floor_gap(p) < 0.003:
			landed = true
		if landed:
			if vy > 0.05 and prev_vy <= 0.05:
				peak = 0.0
			if vy > 0.0:
				peak = maxf(peak, _floor_gap(p))
			elif prev_vy > 0.0 and peak > 0.0005:
				bounces.append(peak)
				peak = 0.0
		prev_vy = vy
		if main.ball.at_rest:
			break
	var mm: Array = bounces.map(func(b): return snappedf(b * 1000, 0.1))
	print("landing bounce heights after the jump (mm): %s" % [mm])
	_check(bounces.size() >= 1 and bounces[0] > 0.008 and bounces[0] < 0.1, "the ball bounces once clearly on landing (%s mm)" % [mm])
	_check(bounces.size() <= 4 and (bounces.size() < 2 or bounces[1] < bounces[0] * 0.5), "then the bounces die away quickly")
	_check(main.ball.at_rest, "and it comes to rest")


## Rolling down a ramp onto flat felt is not a landing: no bounce at the foot.
func _test_no_bounce_rolling_off_ramp() -> void:
	main.queue_free()
	await process_frame
	main = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/crypt_sampler.json"
	root.add_child(main)
	for i in 20:
		await physics_frame
	main.ball.place(Vector3(6.0, 0.5, -4))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.LEFT, BallPhysics.speed_for_distance(1.89))
	var hop := 0.0
	for i in 200:
		await physics_frame
		var p: Vector3 = main.ball.global_position
		if p.x < 3.4 and p.x > 2.0:
			hop = maxf(hop, _floor_gap(p))
		if main.ball.at_rest:
			break
	print("rolling down the sampler ramp: hop at the foot %.1f mm" % (hop * 1000))
	_check(hop < 0.003, "rolling down a ramp gives no bounce at the foot (%.1f mm)" % (hop * 1000))


## Too soft to clear the kicker: the ball rolls back off it and stops on the floor.
func _test_kicker_too_slow() -> void:
	main.ball.place(Vector3(0, 0, -0.9))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.64))
	for i in 600:
		await physics_frame
		if main.ball.at_rest:
			break
	var p: Vector3 = main.ball.global_position
	print("kicker 1.1 m/s: rests at %s" % p.snapped(Vector3.ONE * 0.01))
	_check(main.ball.at_rest and absf(p.y - GolfBall.RADIUS) < 0.003, "a soft putt rolls back off the kicker and stops on the felt")


## Straight into the big pillar: the ball comes back, slower.
func _test_pillar() -> void:
	var pillar := Vector3(2, 0, -6)
	main.ball.place(pillar + Vector3(-0.6, 0, 0))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.RIGHT, BallPhysics.speed_for_distance(1.13))
	var back := 0.0
	for i in 120:
		await physics_frame
		var v: Vector3 = main.ball.linear_velocity
		if v.x < -0.05:
			back = Vector3(v.x, 0, v.z).length()
			break
	print("pillar: comes back at %.2f m/s" % back)
	_check(back > 0.3 and back < 1.5, "the pillar bounces the ball back, slower (%.2f m/s)" % back)


## Bounce Lab: drop off a 0.5 m ledge, bounce clearly, and a firm putt hops
## the low wall just past the drop.
func _test_bounce_lab() -> void:
	main.queue_free()
	await process_frame
	main = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/bounce_lab.json"
	root.add_child(main)
	for i in 20:
		await physics_frame
	var h := HoleData.load_json("res://holes/bounce_lab.json")
	_check(HoleValidator.check(h).ok, "Bounce Lab validates")
	main.ball.place(Vector3(0, 0.5, -1.0))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, BallPhysics.speed_for_distance(3.81))
	var peaks: Array[float] = []
	var peak := 0.0
	var prev_vy := 0.0
	var landed := false
	var came_back := false
	for i in 600:
		await physics_frame
		var p: Vector3 = main.ball.global_position
		var vy: float = main.ball.linear_velocity.y
		if p.z < -3.2 and p.y < 0.03:
			landed = true
		if landed:
			if vy > 0.0:
				peak = maxf(peak, _floor_gap(p))
			elif prev_vy > 0.0 and peak > 0.002:
				peaks.append(peak)
				peak = 0.0
		if p.z < -3.5 and p.z > -4.3 and main.ball.linear_velocity.z > 0.1:
			came_back = true
		prev_vy = vy
		if main.ball.at_rest or main.is_holed:
			break
	var mm: Array = peaks.map(func(b): return snappedf(b * 1000, 1))
	print("bounce lab 3.0 m/s: bounces after the 0.5 m drop (mm) %s, ends at z %.2f" % [mm, main.ball.global_position.z])
	_check(peaks.size() >= 2 and peaks[0] > 0.1, "a 0.5 m drop bounces back up over 10 cm (%s mm)" % [mm])
	_check(peaks.size() >= 2 and peaks[1] < peaks[0] * 0.5, "and each bounce is much smaller than the last")
	_check(not came_back and main.ball.global_position.z < -4.3, "the bounce carries the ball over the low wall (ends at z %.2f)" % main.ball.global_position.z)


## Casey (2026-12-20): a fast ball into a spike pit could clip the far wall
## just below the rim and be thrown back up and out. Once a ball is below the
## rim inside a pit it must never climb back above it.
func _test_pit_no_escape() -> void:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	h.add_tile("pit", 0, 0, -1)
	h.add_tile("plaza", 0, 0, -2)
	h.add_tile("cup", 0, 0, -3)
	var worst := -INF
	var line := ""
	for sp in [6.0, 8.0, 9.5, 10.5, 11.5, 12.0]:
		main.queue_free()
		await process_frame
		main = load("res://main.tscn").instantiate()
		main.hole_data = h
		root.add_child(main)
		for i in 20:
			await physics_frame
		main.ball.place(Vector3(0, 0, 0.3))
		for i in 3:
			await physics_frame
		main.ball.putt(Vector3.FORWARD, sp, 20.0)
		var below := false
		var rise := -INF
		for f in 120:
			await physics_frame
			var p: Vector3 = main.ball.global_position
			var in_pit := p.z < -1.5 and p.z > -2.5
			if in_pit and p.y < GolfBall.RADIUS - 0.012:
				below = true
			if below:
				rise = maxf(rise, p.y - GolfBall.RADIUS)
			if p.y < -0.6:
				break
		line += " %.1f:%.3f" % [sp, rise]
		worst = maxf(worst, rise)
	print("pit: highest point after dropping below the rim (m) " + line)
	_check(worst < 0.0, "a fast ball that drops below a spike pit's rim never climbs back out (highest %.3f m)" % worst)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
