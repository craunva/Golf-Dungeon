extends SceneTree
## The ball's sounds and volume (scripts/game_sound.gd, roll_sound.gd):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_sound.gd
## Every sound loads, a ball hitting a wall knocks (and rubbing or rattling
## along it doesn't machine-gun), a landing after a drop thuds, the cup rattles
## once and nothing follows it, a fall is silent, and the volumes set
## the buses and are saved.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	GameSound.settings_path = "user://test_sound_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSound.settings_path))
	_test_files()
	_test_volume()
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(20)
	await _test_wall(main)
	await _test_roll(main)
	await _test_landing(main)
	await _test_fall(main)
	await _test_cup(main)
	_check(main.player.get("_opt_volumes") != null and (main.player._opt_volumes as Dictionary).has("Master") and (main.player._opt_volumes as Dictionary).has("SFX"),
			"the desktop options have volume and effects sliders")
	main.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSound.settings_path))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _count(which: String) -> int:
	return GameSound.played.count(which)


func _test_files() -> void:
	var bad: Array[String] = []
	for which in GameSound.SOUNDS:
		for v in GameSound.SOUNDS[which]:
			var st := GameSound.stream(which, v)
			if st == null or st.get_length() <= 0.03 or st.get_length() > 1.5:
				bad.append("%s %d" % [which, v])
	_check(bad.is_empty(), "every sound loads and is short (%s)" % [bad])
	_check(GameSound.wall_db(0.05) < -60.0 and GameSound.wall_db(4.0) > GameSound.wall_db(0.5) + 10.0,
			"wall knocks: a touch is silent, harder is louder")
	_check(GameSound.land_db(4.0) > GameSound.land_db(1.0) + 6.0, "landings: harder is louder")


	var last := -1
	var twice := 0
	for i in 60:
		var t := GameSound.take("wall_stone", 5)
		twice += 1 if t == last or t < 0 or t > 4 else 0
		last = t
	_check(twice == 0, "no take is played twice running")
	for id in ["dungeon", "fleet", "yule"]:
		var kind := HoleTheme.get_theme(id).wall_sound
		_check(kind == ("stone" if id == "dungeon" else "wood") and GameSound.SOUNDS.has("wall_" + kind), "%s rails sound of %s" % [id, kind])


## A putt is heard rolling, quieter as it slows, and not once it lies still.
func _test_roll(main: Node) -> void:
	var ball: GolfBall = main.ball
	var roll := ball.get_node("RollSound") as RollSound
	_check(RollSound.roll_db(0.0) < -60.0 and RollSound.roll_db(4.0) > RollSound.roll_db(0.4) + 8.0, "rolling: still is silent, faster is louder")
	for which in ["roll_felt", "roll_snow"]:
		var st := GameSound.loop(which) as AudioStreamWAV
		_check(st.loop_mode == AudioStreamWAV.LOOP_FORWARD and st.loop_end > 3 * st.mix_rate, "%s goes round" % which)
	ball.place(main.start_point())
	await _frames(12)
	_check(not roll.is_sounding(), "a ball lying still makes no sound")
	ball.putt(Vector3.FORWARD, 1.5, 12.0)
	await _frames(25)
	var early := roll.speed
	_check(roll.is_sounding() and early > 0.7 and early < 2.0, "a putt is heard rolling (%.2f m/s)" % early)
	await _frames(45)
	_check(roll.speed < early, "slower and softer (%.2f m/s)" % roll.speed)
	await _wait_rest(ball)
	await _frames(40)
	_check(not roll.is_sounding(), "and silent again at rest")


func _test_volume() -> void:
	GameSound.ensure_buses()
	var ok := true
	for bus in GameSound.BUSES:
		ok = ok and AudioServer.get_bus_index(bus) != -1
	_check(ok, "SFX, UI, Ambience and Music buses exist")
	GameSound.set_volume("SFX", 0.5)
	var db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX"))
	_check(absf(db - linear_to_db(0.5)) < 0.01, "effects volume sets the SFX bus (%.1f dB)" % db)
	GameSound.set_volume("SFX", 1.0, false)
	GameSound.load_settings()
	_check(is_equal_approx(GameSound.volume("SFX"), 0.5), "the volume is saved and loads back")
	GameSound.set_volume("Master", 0.0)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "volume 0 mutes")
	_check(is_equal_approx(GameSound.step_volume("Master"), 1.0) and is_equal_approx(GameSound.step_volume("Master"), 0.75), "the VR volume button steps down and wraps to full")
	GameSound.set_volume("Master", 1.0)
	GameSound.set_volume("SFX", 1.0)


## Putts hard across the lane at the start: it hits the side rails.
func _test_wall(main: Node) -> void:
	var ball: GolfBall = main.ball
	var hits := [0]
	var on_bounce := func(_s: float): hits[0] += 1
	ball.bounced.connect(on_bounce)
	GameSound.played.clear()
	var dir := Vector3.RIGHT
	ball.putt(dir, 4.0, 12.0)
	await _frames(240)
	ball.bounced.disconnect(on_bounce)
	var walls := _count("wall_stone")
	_check(hits[0] >= 1 and walls >= 1, "a hard putt into a rail knocks (%d bounces, %d knocks)" % [hits[0], walls])
	_check(walls <= 12, "no machine-gun knocks in 2.7 s (%d)" % walls)
	# Two bounces close together (rattling along a rail) make one knock.
	GameSound.played.clear()
	ball.bounced.emit(2.0)
	ball.bounced.emit(2.0)
	_check(_count("wall_stone") == 1, "bounces within the cooldown knock once")
	ball.bounced.emit(0.05)
	await _frames(ceili((GameSound.WALL_COOLDOWN + 0.05) * Engine.physics_ticks_per_second))
	ball.bounced.emit(0.05)
	_check(_count("wall_stone") == 1, "a ball barely touching a wall is silent")
	await _wait_rest(ball)


func _test_landing(main: Node) -> void:
	var ball: GolfBall = main.ball
	ball.place(main.start_point())
	await _frames(6)
	GameSound.played.clear()
	var got := [-1.0]
	var on_land := func(s: float): got[0] = s
	ball.landed.connect(on_land)
	ball.putt(Vector3.FORWARD, 0.05, 12.0)
	ball.global_position += Vector3(0, 1.0, 0)
	await _frames(120)
	ball.landed.disconnect(on_land)
	_check(got[0] > 2.0 and _count("land") >= 1, "a ball dropped 1 m lands with a thud (%.1f m/s)" % got[0])
	_check(_count("wall_stone") == 0, "a landing is not a wall knock")
	await _wait_rest(ball)


func _test_fall(main: Node) -> void:
	var ball: GolfBall = main.ball
	GameSound.played.clear()
	ball.putt(Vector3.FORWARD, 0.05, 12.0)
	ball.global_position = Vector3(ball.global_position.x, ball.out_of_bounds_y - 1.0, ball.global_position.z)
	await _frames(4)
	_check(GameSound.played.is_empty(), "falling off the course makes no sound (%s)" % [GameSound.played])


func _test_cup(main: Node) -> void:
	for over in [-1, 0, 1]:   # under par, par, over par
		GameSound.played.clear()
		main.is_holed = false
		main.strokes = main.hole.par + over
		main._on_cup_body_entered(main.ball)
		main._on_cup_body_entered(main.ball)
		await create_timer(0.8).timeout
		_check(GameSound.played == ["cup"], "%+d to par: the cup once and nothing after it (%s)" % [over, GameSound.played])
	GameSound.played.clear()
	main.ball.lipped_out.emit()
	_check(GameSound.last_played == "lip", "a lip-out rattles")


func _wait_rest(ball: GolfBall) -> void:
	for i in 400:
		await physics_frame
		if ball.at_rest:
			break
