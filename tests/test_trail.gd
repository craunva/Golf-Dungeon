extends SceneTree
## Ball trail: godot --headless --fixed-fps 90 --path . -s res://tests/test_trail.gd
## A trail follows a moving node, fades out once it stops, never streaks across
## a teleport or while its ball is hidden (a pipe), switches off and saves that,
## and the real ball in main.tscn and CombatPlay's remote balls carry one.

const TEST_SETTINGS := "user://test_trail_settings.cfg"

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	BallTrail.settings_path = TEST_SETTINGS
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	BallTrail.enabled = true
	_test_unit()
	await _test_real_ball()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## Drives _process by hand so the timing is exact.
func _step(trail: BallTrail, mover: Node3D, velocity: Vector3, seconds: float, dt := 1.0 / 90.0) -> void:
	var t := 0.0
	while t < seconds - 1e-6:
		mover.global_position += velocity * dt
		trail._process(dt)
		t += dt


func _test_unit() -> void:
	var mover := Node3D.new()
	root.add_child(mover)
	var trail := BallTrail.new()
	mover.add_child(trail)
	trail.set_process(false)   # stepped by hand

	_step(trail, mover, Vector3.ZERO, 0.3)
	_check(trail.point_count() == 0 and not trail.visible, "at rest: no trail, hidden")

	_step(trail, mover, Vector3(0, 0, -3), 0.3)
	var n := trail.point_count()
	_check(trail.visible and n >= 3 and n <= BallTrail.MAX_POINTS, "moving at 3 m/s: visible with %d points" % n)
	var aabb := (trail.mesh as ImmediateMesh).get_aabb()
	_check(aabb.size.z <= 3.0 * trail.style.lifetime + 0.05, "the trail is no longer than the last %.2f s of travel (%.2f m)" % [trail.style.lifetime, aabb.size.z])

	_step(trail, mover, Vector3(0, 0, -0.3), 0.6)
	_check(trail.visible and trail.point_count() >= 2, "a slow roll (0.3 m/s) still leaves a trail")

	_step(trail, mover, Vector3.ZERO, trail.style.lifetime + 0.05)
	_check(trail.point_count() == 0 and not trail.visible, "stopped: faded out within %.2f s" % trail.style.lifetime)

	_step(trail, mover, Vector3(0, 0, -3), 0.2)
	mover.global_position += Vector3(5, 0, 0)
	trail._process(1.0 / 90.0)
	_check(trail.point_count() == 0 and not trail.visible, "a teleport clears the trail instead of streaking across")
	_step(trail, mover, Vector3.ZERO, 0.2)
	_check(trail.point_count() == 0, "and nothing starts after it while still")

	_step(trail, mover, Vector3(3, 0, 0), 0.2)
	mover.visible = false
	trail._process(1.0 / 90.0)
	_check(trail.point_count() == 0 and not trail.visible, "a hidden ball (in a pipe) has no trail")
	_step(trail, mover, Vector3(3, 0, 0), 0.2)
	_check(trail.point_count() == 0, "and none builds up while hidden")
	mover.visible = true

	_step(trail, mover, Vector3(0, 2, -2), 0.2)
	_check(trail.point_count() >= 3, "a jump (moving up) leaves a trail too")
	BallTrail.set_enabled(false)
	trail._process(1.0 / 90.0)
	_check(not trail.visible and trail.point_count() == 0, "switched off: hidden at once")
	_step(trail, mover, Vector3(0, 0, -3), 0.2)
	_check(trail.point_count() == 0, "and stays off while the ball moves")
	var cfg := ConfigFile.new()
	_check(cfg.load(TEST_SETTINGS) == OK and cfg.get_value("display", "ball_trail", true) == false, "the off switch is saved")
	BallTrail._loaded = false
	BallTrail.enabled = true
	BallTrail.load_setting()
	_check(not BallTrail.enabled, "and read back")
	BallTrail.set_enabled(true)
	mover.queue_free()

	# Looks come from a swappable TrailStyle (future cosmetics).
	var red := TrailStyle.default_style().tinted(Color.RED)
	_check(red.color == Color.RED and TrailStyle.default_style().color != Color.RED, "a tinted style is a copy")
	var m2 := Node3D.new()
	root.add_child(m2)
	var short := BallTrail.new()
	short.style = TrailStyle.new()
	short.style.lifetime = 0.2
	m2.add_child(short)
	short.set_process(false)
	_step(short, m2, Vector3(0, 0, -3), 0.5)
	var len2 := (short.mesh as ImmediateMesh).get_aabb().size.z
	_check(len2 <= 3.0 * 0.2 + 0.05, "a style's lifetime sets the length (%.2f m at 0.2 s)" % len2)
	m2.queue_free()

	var mat := trail.material_override as ShaderMaterial
	_check(trail.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and mat != null
			and mat.shader.code.contains("unshaded"), "cheap: unshaded, no shadow")


func _test_real_ball() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await physics_frame
	var trail := main.ball.get_node_or_null("Trail") as BallTrail
	_check(trail != null, "the ball in main.tscn has a trail")
	if trail == null:
		main.queue_free()
		return
	_check(trail.point_count() == 0, "none at the tee")
	main.take_putt(main.hole.cup - main.ball.global_position, 2.0)
	var most := 0
	for i in 30:
		await process_frame
		most = maxi(most, trail.point_count())
	_check(most >= 3, "a putt leaves a trail (%d points)" % most)
	var t := 0.0
	while not main.ball.at_rest and t < 20.0:
		await physics_frame
		t += 1.0 / 90.0
	for i in 60:
		await process_frame
	_check(trail.point_count() == 0 and not trail.visible, "gone once the ball has stopped")
	main.queue_free()
	await process_frame
	# Other players' balls: checked in test_net (the guest's streamed ball on the host).
