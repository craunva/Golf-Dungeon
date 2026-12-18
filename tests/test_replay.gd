extends SceneTree
## Putt replay (scripts/putt_replay.gd): godot --headless --fixed-fps 90 --path . -s res://tests/test_replay.gd
## A putt is recorded from the hit until the ball stops, the replay shows a
## stand-in ball along the same path while the real one hides, every view
## frames the ball from somewhere near, single player pauses and can't putt
## meanwhile, stopping puts camera, player, ball and pause back, and in VR the
## replay goes on a floating screen without pausing or moving the headset.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await physics_frame
	var replay: PuttReplay = main.replay
	_check(replay != null and not replay.has_replay() and not replay.play(), "no replay before the first putt")
	var ball: GolfBall = main.ball
	var start := ball.global_position
	var dir: Vector3 = (main.hole.cup - main.hole.tee)
	main.take_putt(Vector3(dir.x, 0, dir.z), 3.0, 12.0)
	await physics_frame
	_check(replay.recording, "a putt starts recording")
	var t := 0
	while not ball.at_rest and t < 90 * 20:
		await physics_frame
		t += 1
	await physics_frame
	_check(not replay.recording and replay.has_replay(), "recording ends when the ball stops (%d steps)" % replay.positions.size())
	_check(replay.positions[0].distance_to(start) < 0.05, "the recording starts where the ball was hit")
	var end_pose: Vector3 = replay.pose_at(replay.duration())[0]
	_check(end_pose.distance_to(ball.global_position) < 0.1 or main.is_holed, "and ends where the ball stopped")
	_check(absf(replay.duration() - (replay.positions.size() - 1) / 90.0) < 0.001, "one step a physics tick")

	await _test_desktop(main, replay)
	await _test_vr(main, replay)

	main.queue_free()
	await process_frame
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_desktop(main: Node, replay: PuttReplay) -> void:
	var ball: GolfBall = main.ball
	var player_cam: Camera3D = main.player.camera
	var player: Node = main.player
	var was_holed: bool = main.is_holed
	main.is_holed = false   # so can_putt only depends on the replay
	_check(main.can_putt(), "can putt before the replay")
	_check(replay.play(), "the replay starts once the ball has stopped")
	_check(paused, "single player pauses while the replay plays")
	_check(not ball.visible and replay.stand_in != null and replay.stand_in.visible, "the stand-in shows and the real ball hides")
	_check(root.get_camera_3d() == replay.camera, "the replay camera takes the view")
	_check(player.process_mode == Node.PROCESS_MODE_DISABLED, "the desktop player is switched off")
	_check(not main.can_putt(), "no putting during a replay")
	_check(replay.label_text().begins_with("Replay: "), "the replay says which view it is")
	# Halfway: the stand-in is on the recorded path.
	var half := replay.duration() * 0.5
	replay.advance(half)
	var want: Vector3 = replay.pose_at(half)[0]
	_check(replay.stand_in.global_position.distance_to(want) < 0.001, "the stand-in follows the recording")
	# Every view is near the ball and looks at it.
	var views_ok := true
	for v in PuttReplay.View.size():
		replay.view = v as PuttReplay.View
		replay._place_camera(true)
		var cam := replay.camera
		var to_ball := replay.stand_in.global_position - cam.global_position
		var d := to_ball.length()
		var facing := (-cam.global_basis.z).dot(to_ball.normalized())
		if d > 20.0 or d < 0.3 or facing < 0.6:
			views_ok = false
			print("    view %s: %.2f m, facing %.2f" % [PuttReplay.VIEW_NAMES[v], d, facing])
	_check(views_ok, "all %d views frame the ball from near by" % PuttReplay.View.size())
	replay.view = PuttReplay.View.SIDE
	replay.next_view()
	_check(replay.view == PuttReplay.View.CUP, "next view cycles the angle")
	replay.change_speed(true)
	_check(PuttReplay.SPEEDS[replay.speed_index] == 0.5 and "0.5x" in replay.label_text(), "slow motion")
	replay.change_speed(false)
	# Runs to the end by itself, holds, then stops.
	replay.advance(replay.duration())
	replay.advance(PuttReplay.END_HOLD + 0.1)
	_check(not replay.playing, "the replay ends by itself after the last frame")
	await process_frame
	_check(not paused and ball.visible, "the game runs again and the real ball is back")
	_check(root.get_camera_3d() == player_cam, "the player's camera is back")
	_check(player.process_mode != Node.PROCESS_MODE_DISABLED, "the desktop player is back on")
	_check(main.can_putt(), "putting works again")
	# Esc ends it early.
	replay.play()
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	replay._input(ev)
	_check(not replay.playing and not paused, "Esc ends a replay")
	main.is_holed = was_holed


func _test_vr(main: Node, replay: PuttReplay) -> void:
	var ball: GolfBall = main.ball
	var player_cam: Camera3D = main.player.camera
	replay.force_vr = true
	_check(replay.play(), "a VR replay starts")
	await process_frame
	_check(not paused, "VR never pauses (the head must keep tracking)")
	_check(replay.screen != null and replay.screen.is_inside_tree(), "VR shows the replay on a floating screen")
	var mat := replay.screen.material_override as StandardMaterial3D
	_check(mat != null and mat.albedo_texture is ViewportTexture, "the screen shows the replay camera's picture")
	_check(root.get_camera_3d() == player_cam, "the headset's own camera stays current")
	_check(replay.screen.layers == CaptureKit.HEADSET_LAYER and (replay.camera.cull_mask & CaptureKit.HEADSET_LAYER) == 0,
			"the replay camera doesn't film its own screen")
	var head := player_cam.global_position
	var sd := Vector2(replay.screen.global_position.x - head.x, replay.screen.global_position.z - head.z).length()
	_check(absf(sd - PuttReplay.SCREEN_DISTANCE) < 0.05, "the screen floats in front of the head (%.2f m)" % sd)
	_check(not ball.visible, "the real ball hides in VR too")
	replay.stop()
	await process_frame
	_check(replay.screen == null and ball.visible and not paused, "stopping takes the screen away")
	replay.force_vr = false
	# A new putt (or a new hole) forgets the old one.
	replay.clear()
	_check(not replay.has_replay(), "clear forgets the last putt")
