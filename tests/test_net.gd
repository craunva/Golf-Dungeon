extends SceneTree
## Multiplayer tests:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_net.gd
## Turn rules (TurnManager), the ENet transport, the moving-part clock sync,
## and a real two-player match: this process hosts and a second copy of the
## game (tests/net_peer.gd) joins over 127.0.0.1. Both play Crypt Sampler by
## planner shots, go back to the lobby and the guest leaves; then a new guest
## joins and drops out in the middle of a hole, and the host finishes alone.
## Last, a combat match: both putt at the same time each round, enemy phases
## run on the host, and both sides end with the same strokes and hearts.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_turns_rotation()
	_test_turns_farthest()
	_test_turns_rules()
	_test_turns_leaving()
	_test_turns_round_trip()
	_test_transport()
	_test_clock_sync()
	await _test_status_text()
	await _test_guest_holes_first()
	await _test_match()
	await _test_drop_out()
	await _test_combat_match()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _three(order := TurnManager.Order.ROTATION) -> TurnManager:
	var t := TurnManager.new()
	t.setup([{"id": 1, "name": "A"}, {"id": 5, "name": "B"}, {"id": 9, "name": "C"}],
			Vector3.ZERO, Vector3(0, 0, -10), 3, order)
	return t


func _test_turns_rotation() -> void:
	var t := _three()
	_check(t.phase == TurnManager.PHASE_WAITING and t.current == 0, "nobody plays until everyone has loaded")
	t.start()
	_check(t.current == 1 and t.shot == 1 and t.round == 1, "first player in join order tees off")
	_check(t.shot_done(1, 1, Vector3(0, 0, -4), false, 0), "the shooter's report is taken")
	_check(t.current == 5 and t.player(1).strokes == 1 and t.player(1).pos == Vector3(0, 0, -4), "stroke and ball spot recorded, next player up")
	t.shot_done(5, 2, Vector3(0, 0, -2), false, 0)
	t.shot_done(9, 3, Vector3(0, 0, -1), false, 0)
	_check(t.current == 1 and t.round == 2, "rotation wraps to the first player and starts round 2")
	t.shot_done(1, 4, Vector3.ZERO, true, 0)
	_check(t.player(1).holed and t.player(1).pos == t.cup and t.current == 5, "holed player is done, turn moves on")
	t.shot_done(5, 5, Vector3(0, 0, -9), false, 0)
	_check(t.current == 9, "holed players are skipped")


func _test_turns_farthest() -> void:
	var t := _three(TurnManager.Order.FARTHEST)
	t.start()
	_check(t.current == 1, "farthest: everyone on the tee, join order breaks the tie")
	t.shot_done(1, 1, Vector3(0, 0, -8), false, 0)   # 2 m from the cup
	_check(t.current == 5, "farthest: the players still on the tee go next")
	t.shot_done(5, 2, Vector3(0, 0, -5), false, 0)   # 5 m
	_check(t.current == 9, "farthest: C still on the tee (10 m)")
	t.shot_done(9, 3, Vector3(3, 0, -9), false, 0)   # ~3.2 m
	_check(t.current == 5, "farthest: B at 5 m is farthest now")


func _test_turns_rules() -> void:
	var t := _three()
	t.start()
	_check(not t.shot_done(5, 1, Vector3.ZERO, true, 0), "a report from someone whose turn it is not is refused")
	_check(not t.shot_done(1, 7, Vector3.ZERO, true, 0), "a report quoting the wrong shot number is refused")
	_check(t.current == 1 and t.player(1).strokes == 0, "refused reports change nothing")
	t.shot_done(1, 1, Vector3(0, 0, -3), false, 2)
	_check(t.player(1).strokes == 3, "falling off adds a penalty stroke each time")
	# Pick-up at par + 3 (6 strokes here).
	var u := TurnManager.new()
	u.setup([{"id": 1, "name": "A"}], Vector3.ZERO, Vector3(0, 0, -10), 3, TurnManager.Order.ROTATION)
	u.start()
	for i in 5:
		u.shot_done(1, u.shot, Vector3(0, 0, -1), false, 0)
	_check(u.phase == TurnManager.PHASE_PLAY and u.player(1).strokes == 5, "still playing on 5 strokes")
	u.shot_done(1, u.shot, Vector3(0, 0, -1), false, 1)
	_check(u.player(1).picked_up and u.player(1).strokes == u.stroke_limit() and u.is_finished(), "ball picked up at the stroke limit (par + 3), hole over")
	_check(u.current == 0, "nobody's turn once finished")
	var shot_at_end := u.shot
	u.remove_player(1)
	_check(u.shot == shot_at_end and u.is_finished(), "finishing happens once (later changes do not start a new turn)")


func _test_turns_leaving() -> void:
	var t := _three()
	t.start()
	t.shot_done(1, 1, Vector3(0, 0, -3), false, 0)
	_check(t.current == 5, "B's turn")
	var shot_before := t.shot
	_check(t.remove_player(5) and t.player(5).gone and t.current == 9 and t.shot == shot_before + 1, "the shooter leaving moves the turn on (new shot number)")
	_check(t.remove_player(1) and t.current == 9, "someone else leaving keeps the turn")
	_check(not t.remove_player(1), "leaving twice changes nothing")
	t.remove_player(9)
	_check(t.is_finished(), "everyone gone: hole over")


func _test_turns_round_trip() -> void:
	var t := _three(TurnManager.Order.FARTHEST)
	t.start()
	t.shot_done(1, 1, Vector3(1, 0, -4), false, 1)
	var d := t.to_dict()
	var bytes := var_to_bytes(d)   # what an RPC carries
	var c := TurnManager.from_dict(bytes_to_var(bytes))
	_check(c.to_dict() == d, "state survives the trip over the network")
	_check(c.order == TurnManager.Order.FARTHEST and c.player(1).pos == Vector3(1, 0, -4) and c.player(1).strokes == 2, "copy keeps order, spots and strokes")


func _test_transport() -> void:
	_check(EnetTransport.parse("192.168.1.20") == ["192.168.1.20", EnetTransport.DEFAULT_PORT], "address alone uses the default port")
	_check(EnetTransport.parse(" 10.0.0.5:30001 ") == ["10.0.0.5", 30001], "address:port")
	_check(EnetTransport.parse("") == ["127.0.0.1", EnetTransport.DEFAULT_PORT], "empty means this PC")
	_check(NetTransport.create("enet") is EnetTransport and NetTransport.create("steam") == null, "ENet available, Steam not installed yet")
	var port := 30000 + randi() % 5000
	var a := EnetTransport.new()
	var pa := a.host(port)
	var b := EnetTransport.new()
	var pb := b.host(port)
	_check(pa != null and pb == null and b.last_error.contains("%d" % port), "a second host on the same port fails with a message")
	if pa:
		pa.close()


func _test_clock_sync() -> void:
	var s := NetSession.new()
	var old := MovingPart.clock_origin
	MovingPart.clock_origin = Engine.get_physics_frames() - 100
	s._sync_clock(101)
	_check(Engine.get_physics_frames() - MovingPart.clock_origin == 100, "a clock within 2 frames of the host's is left alone")
	s._sync_clock(400)
	_check(Engine.get_physics_frames() - MovingPart.clock_origin == 400, "a clock further off jumps to the host's")
	MovingPart.clock_origin = old
	s.free()


## Single player is untouched, and a match's HUD reads right (no network).
func _test_status_text() -> void:
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_path = "res://holes/test_hole.json"
	root.add_child(game)
	await process_frame
	_check(game.net == null, "single player has no network glue")
	game.queue_free()
	await process_frame


func _test_match() -> void:
	var port := 35000 + randi() % 5000
	var result_path := "user://net_peer_result.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(result_path))
	var session := NetSession.instance(self)
	var err := session.host(port, "Host")
	_check(err == "" and session.is_host() and session.join_order == [1], "hosting on port %d" % port)
	if err != "":
		return
	var pid := _spawn_peer(port, ["--name=Host", "--result=" + result_path])
	_check(pid > 0, "second copy of the game started")
	if not await _wait_players(session, 2):
		_check(false, "the guest joined the lobby")
		OS.kill(pid)
		return
	_check(true, "the guest joined the lobby")
	var guest: int = session.join_order[1]
	_check(session.player_name(guest) == "Host 2", "a taken name gets a number (\"%s\")" % session.player_name(guest))

	session.order_mode = TurnManager.Order.ROTATION
	session.start_match(HoleData.load_json("res://holes/crypt_sampler.json"))
	var planner: HolePlanner = null
	var my_turns := 0
	var saw_guest_turn := false
	var saw_ghost := false
	var ghost_wrong := false
	var guest_samples := 0
	var puppet_moved := false
	var putted_out_of_turn := false
	var t0 := Time.get_ticks_msec()
	var game: Node = null
	while Time.get_ticks_msec() - t0 < 45000:
		await process_frame
		game = current_scene
		if game == null or game.get("net") == null:
			continue
		var net: NetPlay = game.net
		if net.turns == null or net.turns.phase == TurnManager.PHASE_WAITING:
			continue
		if net.turns.is_finished():
			break
		var ball: GolfBall = game.ball
		if net.turns.current == guest:
			saw_guest_turn = true
			# My ball rests somewhere (unless already holed): it shows as a ghost.
			var want := 0 if net.turns.player(1).holed else 1
			if net.ghost_count() == want:
				saw_ghost = true
			else:
				ghost_wrong = true
			guest_samples = net.samples_received
			if ball.puppet and ball.global_position.distance_to(game.hole.tee) > 0.3:
				puppet_moved = true
			if game.take_putt(Vector3.FORWARD, 1.0):
				putted_out_of_turn = true
		elif game.can_putt():
			if planner == null:
				planner = HolePlanner.new(game.hole)
			var at: Vector3 = ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
			var shot := planner.next_shot(at)
			if game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 2.0):
				my_turns += 1
	var turns := session.turns
	var turns_hole_name: String = session.hole.hole_name if session.hole else "?"
	_check(game != null and game.get("net") != null, "the host loaded the hole with multiplayer on")
	_check(turns != null and turns.is_finished(), "the hole was finished by both players")
	if turns == null:
		OS.kill(pid)
		return
	_check(my_turns >= 2 and saw_guest_turn, "turns alternated (host putted %d times, saw the guest's turn)" % my_turns)
	_check(not putted_out_of_turn, "the host could not putt during the guest's turn")
	_check(saw_ghost and not ghost_wrong, "during the guest's turn the host's ball shows as a ghost only while it is not holed")
	_check(guest_samples > 5 and puppet_moved, "the guest's ball streamed to the host and moved there (%d samples)" % guest_samples)
	var all_holed := true
	for p in turns.players:
		all_holed = all_holed and p.holed and p.strokes >= 1
	_check(all_holed, "both balls holed with strokes counted %s" % [turns.scoreboard().map(func(p): return [p.name, p.strokes])])
	_check(game.score_text().contains("Hole finished") and game.score_text().contains("Host 2"), "the HUD shows the final scoreboard")
	_check(not game.ball.visible and game.net.ghost_count() == 0, "at the end no ball or ghost is left on the course")
	_check(not game.help_panel_text().contains("R  reset") and game.help_panel_text().contains("M  leave the game"), "the help drops the reset key and says M leaves")

	# Back to the lobby together, then the guest leaves.
	session.back_to_lobby()
	t0 = Time.get_ticks_msec()
	while OS.is_process_running(pid) and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	_check(not OS.is_process_running(pid), "the guest followed to the lobby, left and quit")
	if OS.is_process_running(pid):
		OS.kill(pid)
	t0 = Time.get_ticks_msec()
	while session.join_order.size() > 1 and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	_check(session.join_order == [1] and current_scene and current_scene.name == "Lobby", "the host is back in the lobby with the guest gone")

	var text := FileAccess.get_file_as_string(result_path)
	var r: Variant = JSON.parse_string(text)
	_check(r is Dictionary, "the guest wrote its report")
	if r is Dictionary:
		_check(r.joined and r.hole_name == turns_hole_name, "guest joined and got the hole over the network (%s)" % r.hole_name)
		_check(int(r.my_turns) >= 1, "guest putted on its own turns (%d)" % int(r.my_turns))
		_check(int(r.samples) > 5 and r.puppet_moved, "the host's ball streamed to the guest and moved there (%d samples)" % int(r.samples))
		_check(int(r.ghosts) >= 1, "guest saw the host's resting ball as a ghost")
		_check(r.finished and r.lobby, "guest saw the hole finish and went back to the lobby")
		var same := true
		for p in r.final.get("players", []):
			var mine := turns.player(int(p.id))
			same = same and int(p.strokes) == mine.strokes and bool(p.holed) == mine.holed
		_check(same, "guest's final scores match the host's")
	session.leave()


func _spawn_peer(port: int, args: Array) -> int:
	return OS.create_process(OS.get_executable_path(), ["--headless", "--fixed-fps", "90",
			"--path", ProjectSettings.globalize_path("res://"), "-s", "res://tests/net_peer.gd", "--",
			"--port=%d" % port] + args)


func _wait_players(session: NetSession, n: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while session.join_order.size() != n and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	return session.join_order.size() == n


## A guest leaves in the middle of a hole: the host takes them out of the
## turns (it was their turn) and finishes alone.
func _test_drop_out() -> void:
	var session := NetSession.instance(self)
	var port := 41000 + randi() % 5000
	_check(session.host(port, "Host") == "", "hosting again")
	var pid := _spawn_peer(port, ["--name=Quitter", "--leave-after=1", "--result=user://net_peer_quit.json"])
	if not await _wait_players(session, 2):
		_check(false, "second guest joined")
		OS.kill(pid)
		return
	var guest: int = session.join_order[1]
	session.order_mode = TurnManager.Order.FARTHEST
	session.start_match(HoleData.load_json("res://holes/crypt_sampler.json"))
	var planner: HolePlanner = null
	var t0 := Time.get_ticks_msec()
	var game: Node = null
	while Time.get_ticks_msec() - t0 < 45000:
		await process_frame
		game = current_scene
		if game == null or game.get("net") == null:
			continue
		var turns := session.turns
		if turns == null or turns.phase == TurnManager.PHASE_WAITING:
			continue
		if turns.is_finished():
			break
		if game.can_putt():
			if planner == null:
				planner = HolePlanner.new(game.hole)
			var at: Vector3 = game.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
			var shot := planner.next_shot(at)
			game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 2.0)
	var turns := session.turns
	_check(turns != null and turns.player(guest).get("gone", false), "the guest who left is marked as gone")
	_check(turns != null and turns.is_finished() and turns.player(1).holed, "the host finished the hole alone")
	_check(game != null and game.score_text().contains("left"), "the scoreboard says who left")
	var t1 := Time.get_ticks_msec()
	while OS.is_process_running(pid) and Time.get_ticks_msec() - t1 < 10000:
		await process_frame
	if OS.is_process_running(pid):
		OS.kill(pid)
	var r: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://net_peer_quit.json"))
	_check(r is Dictionary and r.left_mid_hole and int(r.my_turns) == 1, "the guest putted once, then left on its next turn")
	session.leave()


## Casey's bug (2026-12-01): when the guest holed out first, the host could
## not putt any more. The host's ball had been replaying the guest's putt into
## the cup; handing it back to the host's physics at the cup made the cup
## sensor count it as holed. One process: the host plays for real, a pretend
## guest (id 7) streams a putt into the cup and reports it holed.
func _test_guest_holes_first() -> void:
	var session := NetSession.instance(self)
	var port := 46000 + randi() % 3000
	if session.host(port, "Host") != "":
		_check(false, "hosting for the hole-out test")
		return
	session.switch_scenes = false
	var h := HoleData.load_json("res://holes/test_hole.json")
	session.hole = h
	session.in_match = true
	session.turns = TurnManager.new()
	session.turns.setup([{"id": 1, "name": "Host"}, {"id": 7, "name": "Guest"}], h.tee, h.cup, h.par, TurnManager.Order.ROTATION)
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 10:
		await physics_frame
	_check(game.net != null and game.can_putt(), "host's turn first")
	# Host: a soft putt that stays short of the cup.
	game.take_putt(h.cup - h.tee, 0.8)
	var t0 := Time.get_ticks_msec()
	while session.turns.current != 7 and Time.get_ticks_msec() - t0 < 10000:
		await physics_frame
	_check(session.turns.current == 7 and not game.can_putt(), "guest's turn, host can't putt")
	# Guest streams a putt from the tee into the cup, then reports it holed.
	var shot: int = session.turns.shot
	session.shot_started.emit(7, shot, 2.0)
	var top := h.cup + Vector3(0, GolfBall.RADIUS, 0)
	for i in 30:
		var k := i / 29.0
		session.ball_sample.emit(7, i / 90.0, (h.tee + Vector3(0, GolfBall.RADIUS, 0)).lerp(top, k), Quaternion.IDENTITY)
		await physics_frame
	for i in 15:   # drop into the cup
		session.ball_sample.emit(7, (30 + i) / 90.0, h.cup + Vector3(0, GolfBall.RADIUS - 0.004 * i, 0), Quaternion.IDENTITY)
		await physics_frame
	for i in 20:
		await physics_frame
	_check(game.ball.puppet and game.ball.global_position.distance_to(h.cup) < 0.1, "host's screen shows the guest's ball in the cup")
	session._on_shot(7, shot, h.cup, true, 0)
	for i in 30:
		await physics_frame
	_check(session.turns.current == 1 and session.turns.player(7).holed, "guest holed out, back to the host")
	_check(not game.is_holed and game.can_putt(), "the host can still putt after the guest holed out")
	_check(game.ball.global_position.distance_to(session.turns.player(1).pos) < 0.1, "host's ball is back where it stopped")
	game.queue_free()
	session.leave()
	session.switch_scenes = true
	await process_frame


## Combat co-op over the network: the host runs the referee, both machines
## putt in the same player phase, the enemy phase happens between rounds, and
## the guest ends up with the same scores and hearts as the host.
func _test_combat_match() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.4
	CombatReferee.settle_time = 0.1
	var session := NetSession.instance(self)
	var port := 36000 + randi() % 4000
	var result_path := "user://net_peer_combat.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(result_path))
	_check(session.host(port, "Host") == "", "hosting a combat match")
	var pid := _spawn_peer(port, ["--name=Guest", "--result=" + result_path])
	if not await _wait_players(session, 2):
		_check(false, "combat guest joined")
		OS.kill(pid)
		return
	var guest: int = session.join_order[1]
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	for e in CombatRules.place_enemies(h, 5, [CombatRules.SLIME, CombatRules.CASTER]):
		h.objects.append(CombatRules.enemy_object(e))   # enemies are part of the hole
	session.start_match(h, true)
	var planner: HolePlanner = null
	var overlap := false
	var guest_moved := false
	var guest_start := Vector3.INF
	var enemy_phases := 0
	var last_phase := ""
	var t0 := Time.get_ticks_msec()
	var game: Node = null
	while Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		game = current_scene
		if game == null or game.get("combat") == null:
			continue
		var cp: CombatPlay = game.combat
		var rules := session.combat
		if rules == null or rules.phase == CombatRules.PHASE_WAITING:
			continue
		if rules.phase != last_phase:
			if rules.phase == CombatRules.PHASE_ENEMY:
				enemy_phases += 1
			last_phase = rules.phase
		if rules.is_finished():
			break
		var gb := cp.remote_ball(guest)
		if gb:
			if guest_start == Vector3.INF:
				guest_start = gb.global_position
			elif gb.global_position.distance_to(guest_start) > 0.3:
				guest_moved = true
			if cp.is_shooting() and cp._remote[guest].streaming:
				overlap = true
		if game.can_putt():
			if planner == null:
				planner = HolePlanner.new(game.hole)
			var at: Vector3 = game.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
			var shot := planner.next_shot(at)
			game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 2.0)
	var rules := session.combat
	_check(game != null and game.get("combat") != null and game.net == null, "the host plays the hole with combat glue, no turn glue")
	_check(rules != null and rules.is_finished(), "the combat hole was finished")
	if rules == null:
		OS.kill(pid)
		return
	_check(enemy_phases >= 1 and rules.round >= 2, "enemy phases ran between rounds (%d, %d rounds)" % [enemy_phases, rules.round])
	_check(overlap, "both golfers putted in the same player phase (the guest's ball rolled while ours did)")
	_check(guest_moved and game.combat.samples_received > 5, "the guest's ball streamed to the host (%d samples)" % game.combat.samples_received)
	_check(game.combat.cutouts.size() == 2, "the host sees both cutouts")
	var done := true
	for p in rules.players:
		done = done and (p.holed or p.picked_up or p.fallen)
	_check(done, "both golfers finished: %s" % [rules.scoreboard().map(func(p): return [p.name, p.strokes, p.hearts])])
	_check(game.score_text().contains("Enter:"), "the host is offered Enter at the end")
	session.back_to_lobby()
	t0 = Time.get_ticks_msec()
	while OS.is_process_running(pid) and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	if OS.is_process_running(pid):
		OS.kill(pid)
	var r: Variant = JSON.parse_string(FileAccess.get_file_as_string(result_path))
	_check(r is Dictionary and r.get("combat", false), "the guest played the combat hole and wrote its report")
	if r is Dictionary:
		_check(int(r.my_turns) >= 1 and int(r.samples) > 5 and r.puppet_moved, "guest putted, and saw the host's ball stream (%d samples)" % int(r.samples))
		_check(int(r.cutouts) == 2, "guest saw both cutouts")
		var same := true
		for p in r.final.get("players", []):
			var mine := rules.player(int(p.id))
			same = same and int(p.strokes) == mine.strokes and int(p.hearts) == mine.hearts and bool(p.holed) == mine.holed
		_check(same and r.finished and r.lobby, "guest's final strokes and hearts match the host's, and it followed to the lobby")
	session.leave()
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]
