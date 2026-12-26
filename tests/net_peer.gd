extends SceneTree
## The second player for test_net.gd: a separate copy of the game that joins
## the test's host on 127.0.0.1, plays its rounds with HolePlanner shots, then
## follows the host back to the mead hall, leaves, and writes what it saw to a
## JSON file for the host test to check. Not a suite on its own (the runner
## only picks up test_*.gd).
##
##   godot --headless --fixed-fps 90 --path . -s res://tests/net_peer.gd -- --port=24680 --name=Bot --result=user://net_peer_result.json [--leave-after=1 [--rejoin]] [--vr]
##
## --leave-after=N: leave the match when N of our putts are done (a player
## dropping out). With --rejoin it joins again straight away and plays on
## (rejoin keeps its strokes and hearts).
## --body=ID: our ghost body (GhostLook); on the second hole we switch to the
## little one, so the host can see a look change arrive mid-match.
## --hall: come in through the multiplayer menu instead, stand in the mead
## hall with the host, follow their pick and come back (_hall_visit).
## --vr (cross-play): each combat hole swaps the desktop player for the VR
## player (no headset, so its hands stay still), so the host sees a VR club
## and the VR shaft shows the hearts. The bot still putts through take_putt.

const TIMEOUT_MS := 60000
## Added to the result file's path: an empty file written when we have read
## the run's last scoreboard.
const END_MARK := ".end"

var result := {"joined": false, "my_turns": 0, "samples": 0, "puppet_moved": false,
		"finished": false, "final": {}, "hall": false, "hole_name": "", "left_mid_hole": false,
		"rejoined": false, "log": []}
## Leave the match when this many of our putts are done.
var _leave_after := 999


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.trim_prefix("--%s=" % key)
	return fallback


func _log(t: String) -> void:
	result.log.append(t)
	print(t)


func _join(session: NetSession) -> bool:
	var err := session.join("127.0.0.1:%d" % int(_arg("port", "24680")), _arg("name", "Bot"))
	if err != "":
		_log("join failed: " + err)
		return false
	var t0 := Time.get_ticks_msec()
	while not session._accepted and Time.get_ticks_msec() - t0 < 15000:
		await process_frame
	return session._accepted


func _run() -> void:
	_leave_after = int(_arg("leave-after", "999"))
	GhostLook.settings_path = "user://net_peer_settings_%d.cfg" % OS.get_process_id()   # never Casey's settings
	NetSession.settings_path = GhostLook.settings_path
	GhostLook.reload()
	GhostLook.set_current({"body": _arg("body", "shroud")})
	var out := _arg("result", "user://net_peer_result.json")
	var session := NetSession.instance(self)
	if "--hall" in OS.get_cmdline_user_args():
		await _hall_visit(session)
		session.leave()
		_write(out)
		return
	result.joined = await _join(session)
	_log("joined: %s" % result.joined)
	if not result.joined:
		_write(out)
		return
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < TIMEOUT_MS:
		await process_frame
		if not session.active:
			_log("session closed")
			break
		var game := current_scene
		if game and game.get("combat") != null:
			if _combat_step(game):
				continue
			# Leaving in the middle of the hole.
			session.leave()
			if "--rejoin" in OS.get_cmdline_user_args() and not result.rejoined:
				for i in 20:
					await process_frame
				_leave_after = 999
				result.rejoined = await _join(session)
				_log("rejoined: %s" % result.rejoined)
				_combat_game = null
				continue
			break
		if result.finished and game and game.get("stations") != null:
			result.hall = true
			break
	if Time.get_ticks_msec() - start >= TIMEOUT_MS:
		_log("timed out after %d s" % (TIMEOUT_MS / 1000))
	session.leave()
	_write(out)


func _until(ok: Callable, seconds := 30.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not ok.call() and Time.get_ticks_msec() - t0 < seconds * 1000.0:
		await process_frame
	return ok.call()


func _in_hall() -> bool:
	return current_scene != null and current_scene.get("stations") != null and current_scene.get("party") != null


func _hall_visit(session: NetSession) -> void:
	var lobby: Node = load("res://lobby.tscn").instantiate()
	root.add_child(lobby)
	current_scene = lobby
	await process_frame
	lobby._name_edit.text = _arg("name", "Bot")
	lobby._address_edit.text = "127.0.0.1:%d" % int(_arg("port", "24680"))
	lobby.join_game()
	result.joined = await _until(_in_hall)
	if not result.joined:
		return
	var hub := current_scene
	result.sees_host = await _until(func(): return hub.party.golfers.has(1))
	var said := []
	session.noticed.connect(func(t): said.append(t))
	hub.use_station(hub.station("continue"))   # not ours to pick
	result.refused = RunDirector.current(self) == null and hub.hub_text().contains(hub.GUEST_WAITS)
	result.tried = true
	FileAccess.open(_arg("result", "") + END_MARK, FileAccess.WRITE).close()   # the host may pick now
	result.playing = await _until(func(): return current_scene != null and current_scene.get("combat") != null \
			and current_scene.combat.rules != null, 60.0)
	result.told = said.any(func(t): return String(t).contains("Building"))
	if result.playing:
		result.hole_name = current_scene.hole.hole_name
	result.hall = await _until(_in_hall)
	FileAccess.open(_arg("result", "") + END_MARK, FileAccess.WRITE).close()   # back: the host may close the room
	# The host closes the room: we stay in the hall, on our own.
	result.alone = await _until(func(): return not session.active and current_scene.get("stations") != null and current_scene.party == null)


var _combat_planner: HolePlanner = null
var _host_tee := Vector3.INF
var _combat_game: Node = null
var _combat_hole: HoleData = null
var _stuck_at := 0
var _told_end := false


## One frame of a combat match: putt whenever the rules let us (everyone
## putts at once), record what we saw. False: leave the match now.
func _combat_step(game: Node) -> bool:
	var cp: CombatPlay = game.combat
	if game != _combat_game or game.hole != _combat_hole:
		# A new hole (a connected run switches holes in the same scene).
		if game != _combat_game and "--vr" in OS.get_cmdline_user_args():
			_swap_to_vr(game)
		_combat_game = game
		_combat_hole = game.hole
		_combat_planner = null
		_host_tee = Vector3.INF
		result.finished = false
		result.holes = int(result.get("holes", 0)) + 1
	if game.player and game.player.has_method("set_hearts_text"):
		# Hold the putter hand at the waist, shaft pointing steeply down, as a
		# standing player would: the shaft stretches to reach the floor.
		var hand: Node3D = game.player.putter_hand
		hand.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-60), 0, 0)), Vector3(0.25, 1.05, -0.3))
		var shaft: Label3D = game.player.shaft_hearts
		if shaft.text != "":
			result.vr_hearts = shaft.text
		var len_cm := roundi(-(game.player.head as Node3D).position.z * 100.0)
		if not (result.get("vr_lengths", []) as Array).has(len_cm):
			result.vr_lengths = result.get("vr_lengths", []) + [len_cm]
	result.hole_name = game.hole.hole_name
	result.combat = true
	result.samples = maxi(result.samples, cp.samples_received)
	if cp.rules == null:
		return true
	result.rounds = maxi(int(result.get("rounds", 0)), cp.rules.round)
	result.cutouts = maxi(int(result.get("cutouts", 0)), cp.cutouts.size())
	var session := NetSession.current(self)
	if session and session.run and session.run.over and cp.run_hole_done():
		result.run = session.run.to_dict()
		result.run_text = game.score_text()
		if not _told_end and String(result.run_text).contains("Waiting for the host"):
			# Tell the host test we have read the run's scoreboard: it holds
			# the lobby until this file is there.
			_told_end = true
			FileAccess.open(_arg("result", "user://net_peer_result.json") + END_MARK, FileAccess.WRITE).close()
	if session:
		result.host_body = session.player_look(1).body
	var host_ghost := cp.remote_avatar(1)
	if host_ghost and is_instance_valid(host_ghost):
		result.host_ghost_body = host_ghost.look.body
		result.host_wears = "%s %s" % [host_ghost.look.cloth, host_ghost.look.hat]
	if cp._clubs.has(1):
		result.host_club = PutterModel.style_of(cp._clubs[1].node)
	if int(result.get("holes", 0)) >= 2 and _arg("body", "") != "" and not result.has("switched_body"):
		result.switched_body = true
		GhostLook.set_current({"body": "little_one"})
	var host_ball := cp.remote_ball(1)
	if host_ball:
		if _host_tee == Vector3.INF:
			_host_tee = host_ball.global_position
		elif host_ball.global_position.distance_to(_host_tee) > 0.3:
			result.puppet_moved = true
	if cp.rules.is_finished():
		if not result.finished:
			result.finished = true
			result.final = cp.rules.to_dict()
			result.final.erase("cup")
			for p in result.final.players:
				p.erase("pos")
				p.erase("cairn")
			for e in result.final.enemies:
				e.erase("pos")
			result.final.erase("marks")
			_log("finished")
		return true
	# The first putt of the match gets stuck (as if wedged): the host must
	# take the stroke back and let us putt again in the same round.
	if result.my_turns == 1 and result.holes == 1 and not result.has("stuck_round") and cp.is_shooting() and _arg("leave-after", "") == "":
		result.stuck_round = cp.rules.round
		game.ball.unstick()
		_stuck_at = Time.get_ticks_msec()
		_log("stuck in round %d" % cp.rules.round)
	if result.has("stuck_round") and not result.has("stuck_refunded"):
		var me := cp.rules.player(session.my_id()) if session else {}
		if cp.rules.round == result.stuck_round and not me.is_empty() and int(me.strokes) == 0 and game.can_putt() and game.strokes == 0 \
				and cp.rules.news.any(func(n): return n.contains("got stuck")):
			result.stuck_refunded = true
		elif Time.get_ticks_msec() - _stuck_at < 5000:
			return true   # wait for the host's word before putting again
	if game.can_putt() and result.my_turns >= _leave_after:
		_log("leaving in the middle of the hole")
		result.left_mid_hole = true
		return false
	if game.can_putt():
		if game.player.has_method("move_to_ball"):
			game.player.move_to_ball()   # VR: walk up to the ball (others see the ghost move)
		if _combat_planner == null:
			_combat_planner = HolePlanner.new(game.hole)
		var ball: GolfBall = game.ball
		var at: Vector3 = ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
		var shot := _combat_planner.next_shot(at)
		if game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 2.0):
			result.my_turns += 1
			_log("combat putt %d in round %d" % [result.my_turns, cp.rules.round])
	return true


## Cross-play: play this hole as the VR player (as a headset guest would).
func _swap_to_vr(game: Node) -> void:
	var old: Node = game.player
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.name = "VRPlayer"
	vr.game = game
	game.player = vr
	game.add_child(vr)
	if old:
		old.queue_free()
	_log("playing as the VR player")


func _write(path: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GhostLook.settings_path))
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(result, "  "))
	f.close()
	# Give ENet a moment to send the disconnect before the process ends.
	for i in 10:
		await process_frame
	quit(0)
