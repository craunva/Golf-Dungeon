extends SceneTree
## Desktop putting (design doc "Desktop putting feel", milestone 1): mouse
## swing, crouch to read, follow cam, near-miss slow-down and the options.
## godot --headless --fixed-fps 90 -s res://tests/test_desktop.gd

const DP := preload("res://scripts/desktop_player.gd")
const TEST_SETTINGS := "user://test_desktop_settings.cfg"

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DP.settings_path = TEST_SETTINGS
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	var vrp: GDScript = load("res://scripts/vr_player.gd")
	_check(is_equal_approx(vrp.hit_speed(1.7), vrp.VR_POWER_SCALE * BallPhysics.swing_ball_speed(1.7)),
			"VR putter uses the mouse swing's power curve, scaled by VR_POWER_SCALE")
	_check(is_equal_approx(BallPhysics.swing_ball_speed(1.0), BallPhysics.HIT_GAIN) and is_equal_approx(BallPhysics.swing_ball_speed(6.0), BallPhysics.HIT_GAIN * pow(2.0, BallPhysics.HIT_CURVE) + BallPhysics.HIT_SLAM_GAIN * 4.0),
			"desktop mouse swing uses the shared power curve as written")
	# Casey (2026-12-04): a ball leaving slower than the head lets the club slide
	# through it, so medium VR swings (up to 1.5 m/s) must launch at least as fast.
	var ahead := true
	for h in [0.2, 0.5, 1.0, 1.5]:
		ahead = ahead and vrp.hit_speed(h) >= h
	_check(ahead, "medium VR swings launch the ball at least as fast as the putter head")
	_test_contact_speed()
	_test_tempo()
	await _test_wobble_swing()
	await _test_swing()
	await _test_crouch()
	await _test_sight()
	await _test_free_walk()
	await _test_walk_after_putt()
	await _test_follow_then_walk()
	await _test_turn_warning()
	await _test_walk_start_on_green()
	await _test_follow()
	await _test_slowmo()
	await _test_options()
	await _test_milestone2()
	await _test_hud_help()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _fresh_main(follow := true) -> Node:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await physics_frame
	if follow:
		main.player.cam_mode = DP.CamMode.FOLLOW   # the older suites check the follow cam; walking has its own
	return main


func _free(main: Node) -> void:
	main.queue_free()
	await process_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _wait_rest(main: Node) -> void:
	for i in 300:
		await physics_frame
		if main.ball.at_rest:
			break
	await _frames(3)
	if main.player.is_walking():
		main.player.end_walk()   # the roll ends in a walk now: back to the ball for the next check
		await _frames(30)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Draws back `back` metres over 20 frames, pauses, then pushes at `speed` m/s
## until the ball is hit or `max_steps` pass. One mouse move per frame, like
## real input.
func _swing(dp: Node, back: float, speed: float, max_steps := 200) -> void:
	var px_per_m: float = DP.SWING_PIXELS_PER_METRE / dp.sensitivity
	dp.start_swing()
	for i in 20:
		dp.swing_move(back / 20.0 * px_per_m)
		await physics_frame
	await _frames(5)
	var step := speed / Engine.physics_ticks_per_second * px_per_m
	for i in max_steps:
		dp.swing_move(-step)
		await physics_frame
		if dp.game.strokes > 0:
			break


func _test_swing() -> void:
	var main := await _fresh_main()
	var dp: Node = main.player
	_check(dp.stroke_mode == DP.Stroke.SWING, "mouse swing is the default stroke")
	dp.yaw = 0.3
	await _swing(dp, 0.2, 1.5)
	var v: Vector3 = main.ball.linear_velocity
	var want := BallPhysics.swing_ball_speed(1.5)
	_check(main.strokes == 1, "a pull back and push hits the ball once")
	_check(absf(v.length() - want) < want * 0.04, "ball speed comes from head speed through the VR curve (%.3f, want %.3f)" % [v.length(), want])
	_check(Vector3(v.x, 0, v.z).normalized().dot(dp.aim_direction()) > 0.9999, "swing putt goes along the aim")
	_check(absf(dp.last_swing.get("head", 0.0) - 1.5) < 0.06, "options readout gets the head speed (%.2f)" % dp.last_swing.get("head", 0.0))
	for i in 30:
		dp.swing_move(-20.0)
		await physics_frame
	_check(main.strokes == 1, "pushing on after the hit does not hit again")
	_check(dp._head < 0.0 and dp._head >= -DP.FOLLOW_THROUGH, "the head follows through past the ball, but not far (%.2f)" % dp._head)
	dp.end_swing()
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "letting go frees the mouse")
	await _free(main)

	# A short backswing caps the push.
	main = await _fresh_main()
	dp = main.player
	await _swing(dp, 0.03, 4.0)
	v = main.ball.linear_velocity
	want = BallPhysics.swing_ball_speed(DP.BACKSWING_SPEED_RATIO * 0.03)
	_check(main.strokes == 1 and absf(v.length() - want) < want * 0.04, "a 3 cm backswing caps a flick at %.2f m/s ball (got %.2f)" % [want, v.length()])
	await _free(main)

	# A long backswing and a slam reach the VR cap and no further.
	main = await _fresh_main()
	dp = main.player
	await _swing(dp, 0.6, 20.0)
	v = main.ball.linear_velocity
	_check(main.strokes == 1 and absf(v.length() - BallPhysics.MAX_VR_PUTT_SPEED) < 0.05, "a full slam is capped at the VR limit (%.2f)" % v.length())
	await _free(main)

	# Letting go before the head reaches the ball cancels.
	main = await _fresh_main()
	dp = main.player
	var px: float = DP.SWING_PIXELS_PER_METRE
	dp.start_swing()
	for i in 20:
		dp.swing_move(0.01 * px)
		await physics_frame
	for i in 10:
		dp.swing_move(-0.01 * px)
		await physics_frame
	dp.end_swing()
	await _frames(10)
	_check(main.strokes == 0 and main.ball.at_rest and not dp.swing_active, "letting go before contact cancels the stroke")
	# No backswing: pushing forward does nothing.
	dp.start_swing()
	for i in 20:
		dp.swing_move(-30.0)
		await physics_frame
	_check(main.strokes == 0 and dp._head == 0.0, "pushing without a backswing never hits (head stays at the ball)")
	dp.end_swing()
	# Esc cancels too.
	dp.start_swing()
	dp.swing_move(100.0)
	await physics_frame
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	dp._unhandled_input(esc)
	_check(not dp.swing_active, "Esc cancels a swing")
	# Sensitivity scales the mouse travel.
	dp.sensitivity = 2.0
	dp.start_swing()
	dp.swing_move(100.0)
	await physics_frame
	_check(absf(dp._head - 0.2) < 1e-4, "sensitivity 2: 100 px draws the putter back 20 cm (%.3f)" % dp._head)
	await process_frame
	await process_frame
	var to_head: Vector3 = main.ball.global_position - _putter_head(dp)
	_check(Vector3(to_head.x, 0, to_head.z).length() > 0.19, "the putter model draws back with the mouse (head %.3f m from the ball)" % Vector3(to_head.x, 0, to_head.z).length())
	dp.end_swing()
	dp.sensitivity = 1.0
	await _free(main)


## Builds a head history: pause at `back`, then forward at each speed (m/s)
## for one frame of `dt` each.
func _history(back: float, speeds: Array, dt := 1.0 / 60.0) -> Array[Vector2]:
	var h: Array[Vector2] = []
	for i in 4:
		h.append(Vector2(back, dt))
	var x := back
	for v in speeds:
		x -= v * dt
		h.append(Vector2(x, dt))
	return h


func _test_tempo() -> void:
	var steady := []
	steady.resize(12)
	steady.fill(1.5)
	_check(absf(DP.tempo_change(_history(0.3, steady))) < 1e-4, "tempo: a steady push has no wobble")
	var late := [0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 2.0, 2.0, 2.0]
	var c: float = DP.tempo_change(_history(0.3, late))
	_check(c > 0.6, "tempo: a jab at the end reads as speeding up (%.2f)" % c)
	var slow := [2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 0.7, 0.7, 0.7]
	c = DP.tempo_change(_history(0.3, slow))
	_check(c < -0.6, "tempo: easing off into the ball reads as slowing down (%.2f)" % c)
	_check(DP.tempo_change(_history(0.03, [1.0, 1.0, 1.0])) == 0.0, "tempo: a tiny tap (shorter than two windows) never wobbles")
	var starved := []
	for i in 20:
		starved.append(0.0 if i % 4 == 2 else 1.6)
	c = DP.tempo_change(_history(0.3, starved, 1.0 / 144.0))
	_check(absf(c) < DP.WOBBLE_DEADZONE, "tempo: frames with no mouse input at 144 fps stay smooth (%.2f)" % c)
	var gentle := []
	for i in 12:
		gentle.append(0.5 + i * 0.08)
	c = DP.tempo_change(_history(0.3, gentle))
	_check(absf(DP.face_turn_for(c)) < deg_to_rad(0.5), "tempo: a smoothly accelerating push barely turns the face (%.2f deg)" % rad_to_deg(DP.face_turn_for(c)))
	_check(DP.face_turn_for(0.2) == 0.0 and is_equal_approx(DP.face_turn_for(1.0), deg_to_rad(DP.WOBBLE_MAX_DEG)) 			and is_equal_approx(DP.face_turn_for(-1.0), -deg_to_rad(DP.WOBBLE_MAX_DEG)), "face turn: none inside the dead zone, the most at a full change, sign kept")


## Pushes slowly then jabs: the face closes and the ball starts left of the aim.
func _test_wobble_swing() -> void:
	for on in [true, false]:
		var main := await _fresh_main()
		var dp: Node = main.player
		dp.wobble = on
		var px: float = DP.SWING_PIXELS_PER_METRE
		dp.start_swing()
		for i in 20:
			dp.swing_move(0.25 / 20.0 * px)
			await physics_frame
		await _frames(5)
		var speeds := [0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6]
		for i in 60:
			speeds.append(2.5)
		for v in speeds:
			dp.swing_move(-v / Engine.physics_ticks_per_second * px)
			await physics_frame
			if main.strokes > 0:
				break
		var vel: Vector3 = main.ball.linear_velocity
		var aim: Vector3 = dp.aim_direction()
		var angle := rad_to_deg(Vector3(vel.x, 0, vel.z).signed_angle_to(aim, Vector3.UP))
		if on:
			_check(main.strokes == 1 and angle < -0.5 and angle >= -DP.WOBBLE_MAX_DEG - 0.01, "a jab at the end closes the face: ball starts %.2f deg left of the aim" % -angle)
			await process_frame
			await process_frame
			var face: Vector3 = dp._putter.global_basis.y
			var face_angle := rad_to_deg(Vector3(face.x, 0, face.z).signed_angle_to(aim, Vector3.UP))
			_check(absf(face_angle - angle) < 0.05, "the putter face visibly turns with it (%.2f deg)" % -face_angle)
			_check(dp.last_swing.get("turn", 0.0) > 0.5 and dp._opt_last.text.contains("closed"), "the options readout names the closed face")
		else:
			_check(main.strokes == 1 and absf(angle) < 0.01, "with tempo wobble off the same jab goes straight")
		dp.end_swing()
		await _free(main)


func _test_contact_speed() -> void:
	var h: Array[Vector2] = []
	for x in [0.2, 0.2, 0.2, 0.2, 0.18, 0.16, 0.14, 0.12, 0.10]:
		h.append(Vector2(x, 0.01))
	_check(is_equal_approx(DP.contact_speed(h), 2.0), "contact speed: steady 2 m/s push (%.2f)" % DP.contact_speed(h))
	h = []
	for x in [0.03, 0.03, 0.03, 0.03, -0.01]:
		h.append(Vector2(x, 1.0 / 60.0))
	_check(is_equal_approx(DP.contact_speed(h), 0.04 * 60.0), "contact speed: a pause at the top is not counted (%.2f)" % DP.contact_speed(h))
	h = []
	for x in [0.3, 0.25, 0.20, 0.20, 0.15]:
		h.append(Vector2(x, 0.01))
	_check(is_equal_approx(DP.contact_speed(h), 0.1 / 0.03), "contact speed: a frame with no mouse input mid-push is averaged in (%.2f)" % DP.contact_speed(h))
	h = []
	for x in [0.0, 0.1, 0.2, 0.15, 0.1]:
		h.append(Vector2(x, 0.01))
	_check(is_equal_approx(DP.contact_speed(h), 5.0), "contact speed: the backswing itself is not counted (%.2f)" % DP.contact_speed(h))


func _brightness(st: AudioStreamWAV) -> float:
	var n := st.data.size() / 2
	var e := 0.0
	var ed := 0.0
	var prev := 0.0
	for i in n:
		var v := float(st.data.decode_s16(i * 2))
		e += v * v
		ed += (v - prev) * (v - prev)
		prev = v
	return sqrt(ed / maxf(e, 1.0))


func _putter_head(dp: Node) -> Vector3:
	var p: Node3D = dp._putter
	return (p.get_node("Head") as Node3D).global_position


## Aiming with a wall between the camera and the ball (Casey, 2026-12-26): the
## camera stays put and the walls in the way wear a cut copy of their material,
## which they take off again once the view is clear, while walking and when putting.
func _test_sight() -> void:
	var main := await _fresh_main()
	var dp: Node = main.player
	var ball: Vector3 = main.ball.global_position
	var before := _looks(main)
	dp.yaw = 0.0   # the tee's end rail (z 1) is behind us
	dp.distance = 2.0
	dp.pitch = deg_to_rad(-5.0)
	await _frames(30)
	var cam: Vector3 = dp.camera.global_position
	_check(absf(cam.distance_to(ball) - 2.0) < 0.01, "a low aim camera is not pulled in by a wall (%.2f m away)" % cam.distance_to(ball))
	_check(dp.sight.open == 1.0 and not dp.sight._worn.is_empty(), "what stands in the way turns see-through (%d meshes)" % dp.sight._worn.size())
	var felt_cut := false
	for m in dp.sight._copies:
		felt_cut = felt_cut or (m is ShaderMaterial and m.shader.resource_path.ends_with("felt_grain.gdshader"))
	_check(not felt_cut, "the green stays whole while only a wall is in the way")
	dp.start_walk()
	await _frames(2)
	_check(dp.walker_position().z < 1.0, "Tab from behind a wall starts the walk on the ball's side (z %.2f, rail at 1)" % dp.walker_position().z)
	_check(dp.sight._worn.is_empty(), "walls are whole again while walking")
	dp.end_walk()
	await _frames(30)
	_check(dp.sight.open == 1.0, "and see-through again back at the ball")
	dp.pitch = deg_to_rad(-70.0)
	await _frames(30)
	_check(dp.sight._worn.is_empty(), "nothing is see-through once the view is clear")
	_check(_looks(main) == before, "every mesh has its own material back")
	await _free(main)


## Material of every mesh, to compare.
func _looks(n: Node) -> Dictionary:
	var out := {}
	for m in n.find_children("*", "MeshInstance3D", true, false):
		if m.name.begins_with("Merged"):
			out[m.get_instance_id()] = m.material_override
	return out


func _test_crouch() -> void:
	var main := await _fresh_main()
	var dp: Node = main.player
	var ball: Vector3 = main.ball.global_position
	var cam: Camera3D = dp.camera
	var stand_y: float = cam.global_position.y
	dp._crouch_key = true
	await _frames(60)
	_check(absf(cam.global_position.y - (ball.y + DP.CROUCH_EYE)) < 0.01, "crouching drops the camera to ball height (%.3f over the ball)" % (cam.global_position.y - ball.y))
	var fwd := -cam.global_basis.z
	_check(fwd.dot(dp.aim_direction()) > 0.999, "crouched camera looks along the aim")
	_check(not dp._putter.visible, "the putter is out of the way while crouched")
	dp.yaw += 0.4
	await process_frame
	await process_frame
	fwd = -cam.global_basis.z
	_check(fwd.dot(dp.aim_direction()) > 0.999, "aiming still works while crouched")
	dp._crouch_key = false
	await _frames(60)
	_check(absf(cam.global_position.y - stand_y) < 0.01 and dp._putter.visible, "letting go stands back up")
	# Middle mouse crouches too.
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_MIDDLE
	mb.pressed = true
	dp._unhandled_input(mb)
	await _frames(60)
	_check(dp.crouch > 0.99, "holding middle mouse crouches")
	mb.pressed = false
	dp._unhandled_input(mb)
	await _free(main)


## Free walking (2026-12-03): Tab leaves the ball and walks from the camera,
## WASD moves along the view and keeps to floors, right-drag looks, no
## putting while walking, Tab or a click goes back to the ball.
## Casey (2026-12-19): a walk never starts off the hole: when the spot under
## the camera (or our putting stance) has no hole floor, it starts on the
## green just behind the ball instead.
func _test_walk_start_on_green() -> void:
	var main := await _fresh_main(false)
	var dp: Node = main.player
	await _wait_rest(main)
	var ball: Vector3 = main.ball.global_position
	var near := ball + Vector3(0.3, 0, 0.3)
	var p: Vector3 = dp.walk_start_point(near)
	_check(Vector2(p.x - near.x, p.z - near.z).length() < 0.01 and absf(p.y - (ball.y - GolfBall.RADIUS)) < 0.1,
			"a spot over the green: the walk starts right there")
	var off := ball + Vector3(60, 3, 60)
	p = dp.walk_start_point(off)
	var flat := Vector2(p.x - ball.x, p.z - ball.z).length()
	_check(flat < DP.BALL_STAND_BACK + 0.05 and not is_nan(dp._green_floor(p.x, p.z, p.y)),
			"a spot off the hole: the walk starts on the green at the ball (%.2f m from it)" % flat)
	var aim: Vector3 = dp.aim_direction()
	_check(flat < 0.05 or Vector2(p.x - ball.x, p.z - ball.z).normalized().dot(Vector2(-aim.x, -aim.z).normalized()) > 0.9,
			"just behind the ball along the aim")
	# Tab with the aim camera hanging past the edge (pulled far back).
	dp.distance = 40.0
	await _frames(30)
	var cam: Vector3 = dp.camera.global_position
	var cam_on := not is_nan(dp._green_floor(cam.x, cam.z, ball.y - GolfBall.RADIUS))
	var yaw_before: float = atan2(-(-dp.camera.global_basis.z).x, -(-dp.camera.global_basis.z).z)
	var key := InputEventKey.new()
	key.keycode = KEY_TAB
	key.pressed = true
	dp._input(key)
	await _frames(3)
	var w: Vector3 = dp.walker_position()
	if cam_on:
		print("  (the far camera still hangs over the hole here; Tab case not checked)")
	else:
		_check(dp.is_walking() and Vector2(w.x - ball.x, w.z - ball.z).length() < DP.BALL_STAND_BACK + 0.05,
				"Tab with the camera off the hole starts the walk on the green at the ball")
		_check(absf(angle_difference(dp._walk_yaw, yaw_before)) < 0.05, "keeping the view direction")
	dp.end_walk()
	dp.distance = DP.new().distance
	await _free(main)


## Casey (2026-12-18): the last golfer's 30 s timer is announced as it
## starts, walking or at the ball, with a cue and (walking) how to get back,
## and again more strongly at 10 s left.
func _test_turn_warning() -> void:
	var main := await _fresh_main(false)
	var dp: Node = main.player
	var cp: CombatPlay = main.combat
	_check(cp != null, "combat runs on the hole")
	if cp == null:
		await _free(main)
		return
	dp.start_walk()
	await _frames(3)
	CombatSound.last_played = ""
	cp.timer_id = cp.my_id()
	cp.timer_walk = false
	cp.timer_left = 30.0
	await _frames(3)
	_check(dp.alert_text().contains("30 s") and dp.alert_text().contains("Tab"), "the timer is announced the moment it starts, with the way back (%s)" % dp.alert_text())
	_check(CombatSound.last_played == "turn", "with a sound cue while walking")
	_check(cp.status_text(false).contains("30 s left"), "and the HUD counts it down")
	cp.timer_left = 9.6
	await _frames(3)
	_check(CombatSound.last_played == "turn" and dp.alert_text().contains("10 s left") and dp.alert_text().contains("Tab"), "a stronger banner at 10 s left, no second sound (%s)" % dp.alert_text())
	_check(cp.status_text(false).contains("10 s left"), "the HUD's countdown ticks")
	cp.timer_left = -1.0
	cp.timer_id = 0
	await _frames(3)
	dp.end_walk()
	await _frames(30)
	CombatSound.last_played = ""
	cp.timer_id = cp.my_id()
	cp.timer_left = 30.0
	await _frames(3)
	_check(dp.alert_text().contains("30 s") and not dp.alert_text().contains("Tab") and CombatSound.last_played == "turn", "at the ball it is announced too, without the way back (%s)" % dp.alert_text())
	cp.timer_id = 0
	cp.timer_left = -1.0
	# VR (Casey, 2026-12-18): the same two cues, no screen banner.
	await _frames(3)
	dp._alert_t = 0.0
	main.is_vr = true
	CombatSound.last_played = ""
	cp.timer_id = cp.my_id()
	cp.timer_left = 30.0
	await _frames(3)
	_check(CombatSound.last_played == "turn" and dp.alert_text() == "", "VR hears the chime as the timer starts, with no banner")
	cp.timer_left = 9.6
	await _frames(3)
	_check(CombatSound.last_played == "turn", "and no second sound at 10 s left")
	cp.timer_id = 0
	cp.timer_left = -1.0
	await _frames(2)
	main.is_vr = false
	await _free(main)


## Casey (2026-12-18): the default follow cam watches the roll while the
## ghost waits where we putted from; when the ball stops we walk from there,
## mouse locked, not taken to the ball; Tab still goes back to it.
func _test_follow_then_walk() -> void:
	var main := await _fresh_main(false)
	var dp: Node = main.player
	_check(dp.cam_mode == DP.CamMode.FOLLOW, "a fresh desktop player follows the ball after a putt")
	var stand: Vector3 = dp.avatar_pose().pos
	main.take_putt(Vector3.FORWARD, 2.0)
	await _frames(30)
	_check(dp._following and not dp.is_walking(), "the follow cam watches the roll")
	_check(dp.avatar_pose().pos.distance_to(stand) < 0.05, "meanwhile others see the ghost where we putted from")
	for i in 900:
		await physics_frame
		if main.ball.at_rest:
			break
	await _frames(3)
	var ball: Vector3 = main.ball.global_position
	_check(dp.is_walking() and Vector2(dp.walker_position().x - stand.x, dp.walker_position().z - stand.z).length() < 0.05,
			"when the ball stops we walk on from our putting spot")
	_check(Vector2(dp.walker_position().x - ball.x, dp.walker_position().z - ball.z).length() > 0.5 and dp._walk_captured,
			"not taken to the ball, and the mouse is locked")
	var look := Vector3(-sin(dp._walk_yaw), 0, -cos(dp._walk_yaw))
	var to_ball := Vector3(ball.x - stand.x, 0, ball.z - stand.z).normalized()
	_check(look.dot(to_ball) > 0.95, "looking at the ball")
	await _frames(60)
	_check(dp.camera.global_position.distance_to(dp.walker_position() + Vector3(0, dp.walk_eye, 0)) < 0.1, "the camera glides from the follow view into the walk")
	var key := InputEventKey.new()
	key.keycode = KEY_TAB
	key.pressed = true
	dp._input(key)
	await _frames(30)
	_check(not dp.is_walking() and main.can_putt() and not dp._walk_captured, "Tab goes back to the ball to putt")
	await _free(main)


## Casey (2026-12-18): after a putt the desktop player walks as their ghost
## from where the camera stood, isn't moved when the ball stops, and goes back
## to the ball themselves; the mouse is locked while walking and let go for
## the aim, the options and help.
func _test_walk_after_putt() -> void:
	var main := await _fresh_main()
	var dp: Node = main.player
	_check(DP.new().cam_mode == DP.CamMode.FOLLOW, "the follow cam is the default (walking right away is an option)")
	dp.cam_mode = DP.CamMode.WALK
	var cam_before: Vector3 = dp.camera.global_position
	var want: Vector3 = dp.walk_start_point(cam_before)   # the camera's spot, or the ball if it hangs off the hole
	main.take_putt(Vector3.FORWARD, 2.0)
	await _frames(3)
	_check(dp.is_walking(), "right after the putt the player walks")
	_check(Vector2(dp.walker_position().x - want.x, dp.walker_position().z - want.z).length() < 0.05,
			"from where the camera stood, or on the green at the ball if that is off the hole")
	_check(dp._walk_captured and dp.wants_walk_capture(), "walking locks the mouse")
	var turned: float = dp._walk_yaw
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(100, 0)
	dp._walk_input(mm)
	_check(dp._walk_yaw < turned - 0.1, "plain mouse movement turns the view, no button held")
	_check(not main.can_putt() or not dp.is_walking(), "no putting from afar")
	var at: Vector3 = dp.walker_position()
	for i in 900:
		await physics_frame
		if main.ball.at_rest:
			break
	await _frames(10)
	_check(main.ball.at_rest and dp.is_walking() and dp.walker_position().distance_to(at) < 0.05,
			"the ball stopping doesn't move the player back to it")
	_check(dp.avatar_pose().first_person and dp.avatar_pose().pos.distance_to(dp.walker_position()) < 0.01,
			"others see the ghost where the player walks")
	dp.show_options(true)
	await _frames(1)
	_check(not dp._walk_captured, "the options panel frees the mouse")
	dp.show_options(false)
	main.show_help(true)
	await _frames(1)
	_check(not dp._walk_captured, "and so does the help panel")
	main.show_help(false)
	dp._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not dp._walk_captured, "and leaving the window")
	dp._notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	await _frames(1)
	_check(dp._walk_captured, "coming back to a walk locks it again")
	var key := InputEventKey.new()
	key.keycode = KEY_TAB
	key.pressed = true
	dp._input(key)
	await _frames(30)
	_check(not dp.is_walking() and main.can_putt() and not dp._walk_captured, "Tab goes back to the ball to putt, mouse free for the aim")
	var to_ball: Vector3 = main.ball.global_position - dp.camera.global_position
	_check(Vector2(to_ball.x, to_ball.z).length() < DP.MAX_DIST + 0.5, "the camera is back in the aim view at the ball")
	await _free(main)


func _test_free_walk() -> void:
	var main := await _fresh_main()
	var dp: Node = main.player
	var cam: Camera3D = dp.camera
	var ball: Vector3 = main.ball.global_position
	var key := InputEventKey.new()
	key.keycode = KEY_TAB
	key.pressed = true
	dp._input(key)
	await _frames(3)
	_check(dp.is_walking() and dp._putter.visible, "Tab walks: the club stays in view")
	await _frames(60)
	var floor_y: float = ball.y - GolfBall.RADIUS
	_check(absf(dp.walker_position().y - floor_y) < 0.05 and absf(cam.global_position.y - (floor_y + DP.WALK_EYE)) < 0.1,
			"the walker stands on the floor with the eye %.2f m up" % (cam.global_position.y - floor_y))
	var club: Node3D = dp._putter
	var head: Vector3 = (club.get_node("Head") as Node3D).global_position
	var grip: Vector3 = club.global_position
	_check(head.y - grip.y > 0.6 * PutterModel.LENGTH, "the club is held upright, head up (%.2f m above the grip)" % (head.y - grip.y))
	_check(not cam.is_position_behind(grip) and not cam.is_position_behind(head)
			and Rect2(Vector2.ZERO, cam.get_viewport().get_visible_rect().size).has_point(cam.unproject_position(grip.lerp(head, 0.5))),
			"and it is on screen")
	# Looking around with a right-drag.
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_RIGHT
	mb.pressed = true
	dp._unhandled_input(mb)
	var yaw0: float = dp._walk_yaw
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(-100, 0)
	dp._unhandled_input(mm)
	mb.pressed = false
	dp._unhandled_input(mb)
	_check(absf(dp._walk_yaw - yaw0 - 100 * DP.WALK_LOOK_SPEED) < 1e-4, "right-drag turns the view")
	dp._walk_yaw = yaw0
	# Walk forward for a second (down the fairway, the tee faces -Z).
	var from: Vector3 = dp.walker_position()
	for i in 90:
		dp.step_walk(Vector2(0, 1), false, 1.0 / 90.0)
		await physics_frame
	var moved: float = from.distance_to(dp.walker_position())
	_check(absf(moved - DP.WALK_SPEED) < 0.3, "W walks at %.1f m/s (%.2f m in a second)" % [DP.WALK_SPEED, moved])
	_check(Vector3(-sin(yaw0), 0, -cos(yaw0)).dot((dp.walker_position() - from).normalized()) > 0.99, "along the view")
	# Keep walking sideways for a long time: the walker never leaves the floor.
	var on_floor := true
	for i in 360:
		dp.step_walk(Vector2(1, 0), true, 1.0 / 90.0)
		await physics_frame
		var p: Vector3 = dp.walker_position()
		var y := HoleBuilder.floor_below(main.get_world_3d().direct_space_state, p.x, p.z, p.y + 0.3, p.y)
		on_floor = on_floor and not is_nan(y)
	_check(on_floor, "walking off the side stops at the edge (never off the floor)")
	# No putting while walking: a left click goes back to the ball instead.
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	dp._unhandled_input(click)
	_check(not dp.is_walking() and not dp.swing_active, "a left click goes back to the ball, no swing starts")
	await _frames(60)
	_check(cam.global_position.distance_to(ball) < 3.0 and dp._putter.visible and main.can_putt(),
			"the camera is back behind the ball, putter out (%.2f m away)" % cam.global_position.distance_to(ball))
	dp.toggle_walk()
	dp.toggle_walk()
	_check(not dp.is_walking(), "Tab twice: walk and back")
	_check(dp.help_text().contains("Tab"), "the help lists the walk controls")
	await _free(main)


func _test_follow() -> void:
	# Aim 0.5 rad off the line the ball really travels: the follow cam swings
	# round behind the ball and the next aim carries on that way.
	var main := await _fresh_main()
	var dp: Node = main.player
	dp.yaw = 0.5
	main.take_putt(Vector3.FORWARD, 2.0)
	await _frames(90)
	_check(dp._following and absf(dp._follow_yaw) < 0.25, "follow cam swings behind the ball's travel (yaw %.2f)" % dp._follow_yaw)
	var behind: Vector3 = dp.camera.global_position - main.ball.global_position
	_check(behind.z > 0.5, "camera trails behind the ball (%.2f m)" % behind.z)
	for i in 900:
		await physics_frame
		if main.ball.at_rest:
			break
	await process_frame
	_check(main.ball.at_rest and not dp._following and absf(dp.yaw) < 0.25, "after the roll the aim faces the way the ball went (yaw %.2f)" % dp.yaw)
	dp.end_walk()   # the roll ended in a walk (see _test_follow_then_walk)
	await _frames(60)
	var fwd: Vector3 = -dp.camera.global_basis.z
	_check(Vector3(fwd.x, 0, fwd.z).normalized().dot(dp.aim_direction()) > 0.999, "camera settles back into the aim view")

	# Falling: the aim goes back to what it was when the ball was hit.
	dp.yaw = 0.3
	dp._on_putt(1)
	dp._follow_yaw = 1.2
	main.ball.fell_out.emit()
	dp._on_rest()
	_check(is_equal_approx(dp.yaw, 0.3), "after a fall the aim is the one the ball was hit with")
	dp.end_walk()   # that rest ended in a walk

	# A ball in the air: the camera pulls back, and once it drops below where
	# it left the floor it stops following and watches.
	main.ball.place(Vector3(0, 1.2, -1))
	await _frames(5)
	dp._on_putt(1)
	var base_dist: float = dp._follow_dist
	main.ball.wake()
	await _frames(12)
	_check(dp._follow_dist > base_dist + 0.1, "a flying ball makes the camera pull back (%.2f -> %.2f)" % [base_dist, dp._follow_dist])
	for i in 90:
		await physics_frame
		if dp._freeze_cam:
			break
	_check(dp._freeze_cam, "a falling ball stops the camera following")
	var frozen: Vector3 = dp.camera.global_position
	await _frames(5)
	_check(dp.camera.global_position.distance_to(frozen) < 1e-4 or not dp._freeze_cam, "camera holds still and watches the drop")
	for i in 300:
		await physics_frame
		if main.ball.at_rest:
			break
	await process_frame
	_check(not dp._freeze_cam and not dp._following, "the camera comes back once the ball rests")

	# A camera spot behind the tee's end rail is pulled in front of it.
	main.reset_hole()
	await _wait_rest(main)
	var bp: Vector3 = main.ball.global_position
	var spot: Vector3 = dp._clear_of_walls(bp, bp + Vector3(0, 0.1, 3.0))
	_check(spot.z < 1.0 - 0.03 and spot.z > 0.5, "a camera behind a rail pulls in front of it (z %.2f, rail at 1)" % spot.z)
	var open_spot: Vector3 = dp._clear_of_walls(bp, bp + Vector3(0, 0.6, -1.5))
	_check(open_spot.is_equal_approx(bp + Vector3(0, 0.6, -1.5)), "a clear view is left alone")

	# Overhead option.
	dp.cam_mode = DP.CamMode.OVERHEAD
	main.reset_hole()
	await _frames(5)
	main.take_putt(Vector3.FORWARD, 1.5)
	await _frames(50)
	_check(dp.camera.global_position.y - main.ball.global_position.y > 2.0, "overhead mode rises above the ball")
	dp.cam_mode = DP.CamMode.FOLLOW
	await _free(main)


func _test_slowmo() -> void:
	var main := await _fresh_main()
	var dp: Node = main.player
	var cup: Vector3 = main.hole.cup
	var ticks := Engine.physics_ticks_per_second
	# Roll past just outside the rim.
	main.ball.place(Vector3(cup.x + HoleBuilder.CUP_RADIUS + 0.035, cup.y, cup.z + 2.0))
	await _frames(5)
	main.take_putt(Vector3.FORWARD, 2.6)
	var slowed := false
	var step_ok := true
	for i in 200:
		await physics_frame
		if dp.is_slowmo():
			slowed = true
			step_ok = step_ok and is_equal_approx(Engine.time_scale / Engine.physics_ticks_per_second, 1.0 / ticks)
	_check(slowed, "a near miss slows the game down")
	_check(step_ok, "while slowed each physics step is still 1/%d s" % ticks)
	_check(not dp.is_slowmo() and Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == ticks, "full speed returns after half a second")
	_check(not main.is_holed, "the near miss stayed out")

	# A ball skimming over the cup lips out: also slowed.
	main.reset_hole()
	await _frames(5)
	main.ball.place(Vector3(cup.x, cup.y, cup.z + 1.0))
	await _wait_rest(main)
	_check(main.take_putt(Vector3.FORWARD, 4.4), "(lip-out putt taken)")
	slowed = false
	var lipped := [false]
	main.ball.lipped_out.connect(func(): lipped[0] = true)
	for i in 120:
		await physics_frame
		slowed = slowed or dp.is_slowmo()
	# (It comes back off the end rail and drops in afterwards, which is fine.)
	_check(lipped[0] and slowed, "a lip-out slows the game down")
	for i in 600:
		await physics_frame
		if main.ball.at_rest:
			break

	# Off in multiplayer (and anywhere slowmo_allowed is false).
	dp.slowmo_allowed = false
	main.ball.place(Vector3(cup.x + HoleBuilder.CUP_RADIUS + 0.035, cup.y, cup.z + 2.0))
	await _wait_rest(main)
	main.take_putt(Vector3.FORWARD, 2.6)
	slowed = false
	for i in 150:
		await physics_frame
		slowed = slowed or dp.is_slowmo()
	_check(not slowed, "no slow-down when it is not allowed")
	await _free(main)
	_check(Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == ticks, "leaving the hole restores full speed")


func _test_options() -> void:
	var main := await _fresh_main()
	var dp: Node = main.player
	var o := InputEventKey.new()
	o.keycode = KEY_O
	o.pressed = true
	dp._unhandled_input(o)
	_check(dp.options.visible, "O opens the putting options")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	dp._unhandled_input(click)
	_check(not dp.swing_active and not dp.charging, "clicks do not start a stroke while the options are open")
	dp._opt_stroke.pressed.emit()
	_check(dp.stroke_mode == DP.Stroke.METER, "the stroke button switches to the drag meter")
	_check(main.help_panel_text().contains("power meter"), "the help text follows the stroke mode")
	dp._opt_sens.value = 1.5
	_check(is_equal_approx(dp.sensitivity, 1.5), "the slider sets the sensitivity")
	dp._opt_wobble.pressed.emit()
	_check(not dp.wobble, "the wobble button turns tempo wobble off")
	dp._opt_cam.pressed.emit()
	_check(dp.cam_mode == DP.CamMode.STAY, "the camera button cycles the follow mode")
	dp._unhandled_input(o)
	_check(not dp.options.visible, "O closes them")
	dp._unhandled_input(click)
	_check(dp.charging and not dp.swing_active, "in drag meter mode a click charges the meter")
	click.pressed = false
	dp._unhandled_input(click)
	await _free(main)

	main = await _fresh_main(false)
	dp = main.player
	_check(dp.stroke_mode == DP.Stroke.METER and is_equal_approx(dp.sensitivity, 1.5) and dp.cam_mode == DP.CamMode.STAY and not dp.wobble, "the options are saved and load next time")
	await _free(main)


## Milestone 2: drag meter to 12 m/s, impact sounds, camera kick, slope grain.
func _test_milestone2() -> void:
	_check(is_equal_approx(DP.meter_speed(1.0), BallPhysics.MAX_VR_PUTT_SPEED) and is_equal_approx(DP.meter_speed(0.5), BallPhysics.MAX_VR_PUTT_SPEED * 0.25),
			"drag meter: full is the VR cap, half is a quarter (fine control on soft putts)")
	var main := await _fresh_main()
	var dp: Node = main.player
	dp._swing(1.0)
	await _frames(20)
	_check(main.strokes == 1 and absf(dp.last_swing.ball - BallPhysics.MAX_VR_PUTT_SPEED) < 1e-3, "a full meter putts at %.0f m/s" % BallPhysics.MAX_VR_PUTT_SPEED)
	_check(main.last_putt_sound.get("clack_db", -99.0) > main.last_putt_sound.get("tick_db", -99.0), "a hard putt clacks")
	await _free(main)

	# Sounds.
	var soft := PuttSound.params(0.4)
	var hard := PuttSound.params(8.0)
	_check(soft.tick_db > soft.clack_db + 20.0, "a soft putt is a tick (%.0f dB tick, %.0f dB clack)" % [soft.tick_db, soft.clack_db])
	_check(hard.clack_db > hard.tick_db + 20.0, "a hard putt is a clack")
	_check(hard.clack_db > soft.tick_db + 6.0, "harder hits are louder")
	_check(hard.pitch < soft.pitch, "harder hits are lower")
	var mid := PuttSound.params(2.0)
	_check(mid.tick_db > -40.0 and mid.clack_db > -40.0, "a medium putt blends both")
	# Recorded wooden knocks Casey picked (GameSound "putt"), short.
	var tick := PuttSound.tick_stream()
	var clack := PuttSound.clack_stream()
	_check(tick != null and clack != null and tick != clack and clack.get_length() < 0.4 and tick.get_length() > 0.05,
			"tick and clack are two short recorded knocks (%.2f s, %.2f s)" % [tick.get_length() if tick else 0.0, clack.get_length() if clack else 0.0])
	main = await _fresh_main()
	main.take_putt(Vector3.FORWARD, 0.5)
	_check(main.last_putt_sound.get("tick_db", -99.0) > main.last_putt_sound.get("clack_db", -99.0), "every putt plays its sound (soft: tick)")
	var players := main.find_children("*", "AudioStreamPlayer3D", false, false)
	_check(players.size() >= 1, "the hit sound plays at the ball")

	# Camera kick.
	dp = main.player
	_check(dp.kick_for(2.0) == 0.0 and is_equal_approx(dp.kick_for(12.0), deg_to_rad(DP.KICK_MAX_DEG)), "camera kick: none on soft putts, the most at the cap")
	dp.camera_kick = false
	_check(dp.kick_for(12.0) == 0.0, "camera kick can be turned off")
	dp.camera_kick = true
	await _wait_rest(main)
	main.reset_hole()
	await _wait_rest(main)
	main.take_putt(Vector3.FORWARD, 10.0)
	var max_off := 0.0
	for i in 20:
		await process_frame
		var to_ball: Vector3 = (main.ball.global_position - dp.camera.global_position).normalized()
		max_off = maxf(max_off, rad_to_deg(acos(clampf(to_ball.dot(-dp.camera.global_basis.z), -1.0, 1.0))))
	_check(max_off > 0.2 and max_off < DP.KICK_MAX_DEG + 0.5, "a hard hit nods the camera a little (%.2f deg)" % max_off)
	for i in 90:
		await process_frame
	var to_ball2: Vector3 = (main.ball.global_position - dp.camera.global_position).normalized()
	_check(to_ball2.dot(-dp.camera.global_basis.z) > 0.9999, "the kick dies away")
	await _free(main)

	# Slope grain on the Crypt Sampler's ramp and the showroom's shaped tiles.
	for path in ["res://holes/crypt_sampler.json", "res://holes/tile_showroom.json", "res://holes/sculpt_sampler.json"]:
		var h := HoleData.load_json(path)
		var holder := Node3D.new()
		root.add_child(holder)
		# Unmerged, so the overlays are still their own nodes (test_perf checks the merge keeps them).
		HoleBuilder.build(h, holder, HoleTheme.get_theme(h.theme), {"merge": false})
		var overlays := holder.find_children("Felt*", "MeshInstance3D", true, false)
		overlays.append_array(holder.find_children("SculptFelt*", "MeshInstance3D", true, false))
		var all_grain := overlays.size() > 0
		for o in overlays:
			var m: Material = o.material_override
			all_grain = all_grain and m is ShaderMaterial and (m as ShaderMaterial).shader == HoleBuilder.GRAIN_SHADER
		_check(all_grain, "%s: every slope overlay uses the grain shader, no tint (%d overlays)" % [h.hole_name, overlays.size()])
		if path.contains("crypt"):
			_check(holder.find_children("FeltSlope*", "MeshInstance3D", true, false).size() >= 1, "the ramp gets a grain overlay")
		holder.queue_free()
	await process_frame


## The HUD keeps only hole, par and strokes; the controls hide behind H or
## the "?" button (Casey, 2026-12-01: the HUD text was overwhelming).
func _test_hud_help() -> void:
	var main := await _fresh_main()
	var hud: String = main.hud_card.plain_text()
	_check(hud.contains("Par") and hud.contains("Strokes") and hud.split("\n").size() == 2,
			"the HUD card: par and strokes, and the hearts (%s)" % hud.replace("\n", " | "))
	_check(not hud.contains("mouse") and not hud.contains("options"), "no control hints on the HUD")
	_check(main.help_button.visible and not main.help_panel.visible, "a help button shows, the help panel starts hidden")
	var h := InputEventKey.new()
	h.keycode = KEY_H
	h.pressed = true
	main._unhandled_input(h)
	_check(main.help_panel.visible and main._help_label.text.contains("aim") and main._help_label.text.contains("O  putting options"),
			"H opens the help with the controls")
	main._unhandled_input(h)
	_check(not main.help_panel.visible, "H closes it")
	main.help_button.pressed.emit()
	_check(main.help_panel.visible, "the button opens it too")
	main.help_button.pressed.emit()
	_check(not main.help_panel.visible, "and closes it")
	main.is_holed = true
	main.strokes = main.hole.par
	main._refresh_hud()
	_check(main.hud_card.plain_text().contains("Par") and main.hud_card.plain_text().contains("R: play again"),
			"after holing the HUD shows the result and what to press next")
	_check(not "R: play again" in "\n".join(PackedStringArray(main.hud_info().lines)), "the card's info leaves out the keys (the VR wrist shows it too)")
	await _free(main)
