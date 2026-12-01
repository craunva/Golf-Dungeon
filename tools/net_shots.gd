extends SceneTree
## Renders the multiplayer views to PNGs for checking by eye: the host's lobby
## with a guest in it, the hole while the guest putts (ghost ball, the guest's
## club, turn HUD) and the final scoreboard. The guest is a headless copy of
## the game (tests/net_peer.gd) on 127.0.0.1.
##   godot --path . -s res://tools/net_shots.gd -- --desktop --out=<path prefix>
## Needs a window (not --headless).


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://net_"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var port := 42000 + randi() % 3000
	change_scene_to_file("res://lobby.tscn")
	await _wait(0.5)
	var lobby: Node = current_scene
	lobby._name_edit.text = "Casey"
	lobby.host_game(port)
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--fixed-fps", "90",
			"--path", ProjectSettings.globalize_path("res://"), "-s", "res://tests/net_peer.gd", "--",
			"--port=%d" % port, "--name=Bob", "--result=user://net_shots_peer.json"])
	var session := NetSession.instance(self)
	var t0 := Time.get_ticks_msec()
	while session.join_order.size() < 2 and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	await _wait(0.3)
	await _shot(out + "lobby.png")
	lobby._hole_pick.select(lobby._holes.find_custom(func(e): return e.get("path", "") == "res://holes/crypt_sampler.json"))
	# These views show the turn-based mode, which the lobby no longer offers.
	session.order_mode = TurnManager.Order.ROTATION
	session.start_match(HoleData.load_json("res://holes/crypt_sampler.json"), false)
	# Host's first putt, then watch the guest's.
	var putted := false
	var shot_taken := false
	var watched := false
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 40000:
		await process_frame
		var game: Node = current_scene
		if game == null or game.get("net") == null or game.net.turns == null:
			continue
		var net: NetPlay = game.net
		if net.turns.is_finished():
			break
		if game.can_putt():
			if putted and not shot_taken:
				await _wait(0.5)
				await _shot(out + "my_turn.png")
				shot_taken = true
			var at: Vector3 = game.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
			var shot := HolePlanner.new(game.hole).next_shot(at)
			await _wait(0.4)
			game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 2.0)
			putted = true
		elif putted and net.turns.current != 1 and net.samples_received > 15 and not watched:
			watched = true
			await _shot(out + "watching.png")
	await _wait(1.0)
	await _shot(out + "finished.png")
	session.back_to_lobby()
	await _wait(2.0)
	if OS.is_process_running(pid):
		OS.kill(pid)
	session.leave()
	quit()


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var p := ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path
	print("saved %s (%s)" % [p, error_string(img.save_png(p))])
