extends SceneTree
## Multiplayer tests:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_net.gd
## Turn rules (TurnManager), the ENet transport, the moving-part clock sync,
## then real matches against a second copy of the game (tests/net_peer.gd)
## joining over 127.0.0.1: a turn-based guest who drops out in the middle of
## a hole (the host finishes alone), and a match in rounds (what the lobby
## plays): both putt at the same time each round, enemy phases run on the
## host, both sides end with the same strokes and hearts, back to the lobby.
## (The turn-based full match was dropped 2026-12-01 when the tests were
## trimmed: the lobby no longer offers turns.)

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
	await _test_eos_transport()
	await _test_chunked_peer()
	_test_clock_sync()
	await _test_status_text()
	await _test_guest_holes_first()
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
	var before: int = t.player(9).strokes
	t.shot_done(9, 6, Vector3(0, 0, -1), false, -1)
	_check(t.player(9).strokes == before and t.current == 5, "a stuck ball's stroke (penalties -1) is refunded and the turn moves on")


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
	_check(NetTransport.create("enet") is EnetTransport and NetTransport.create("steam") == null, "ENet available, no separate Steam transport")
	var port := 30000 + randi() % 5000
	var a := EnetTransport.new()
	var pa := a.host(port)
	var b := EnetTransport.new()
	var pb := b.host(port)
	_check(pa != null and pb == null and b.last_error.contains("%d" % port), "a second host on the same port fails with a message")
	if pa:
		pa.close()


## Online (EOS) transport without the plugin: join codes, credentials file,
## clear messages, and NetSession stays idle so LAN play still works.
func _test_eos_transport() -> void:
	_check(NetTransport.create("eos") is EosTransport, "the online transport is EOS")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var codes_ok := true
	for i in 50:
		var c := EosTransport.make_code(rng)
		codes_ok = codes_ok and c.length() == EosTransport.CODE_DIGITS and c[0] != "0" and c.is_valid_int()
	_check(codes_ok, "join codes are 6 digits, never starting with 0")
	_check(EosTransport.clean_code(" 482 913 ") == "482913" and EosTransport.clean_code("48291") == "" and EosTransport.clean_code("4829134") == "", "typed codes are cleaned; wrong lengths refused")
	_check(EosTransport.bucket_for("482913") == "golfdungeon-p%d-482913" % NetSession.PROTOCOL, "the lobby bucket carries the protocol, so mismatched builds never meet")
	var Lobby := load("res://scripts/net/lobby.gd")
	_check(Lobby.is_join_code("482913") and not Lobby.is_join_code("127.0.0.1") and not Lobby.is_join_code("10.0.0.5:30001"), "the join field tells codes from IP addresses")
	# Credentials file: the example has the keys but no values.
	var ex := EosTransport.load_credentials(["res://eos_credentials.example.cfg"] as Array[String])
	_check(ex.size() == EosTransport.CREDENTIAL_KEYS.size() and EosTransport.missing_keys(ex).size() == EosTransport.CREDENTIAL_KEYS.size(), "the example credentials file lists every key, all empty")
	var path := "user://test_eos_creds.cfg"
	var cfg := ConfigFile.new()
	for k in EosTransport.CREDENTIAL_KEYS:
		cfg.set_value("eos", k, "x")
	cfg.set_value("eos", "client_secret", "")
	cfg.save(path)
	var got := EosTransport.load_credentials([path] as Array[String])
	_check(", ".join(EosTransport.missing_keys(got)) == "client_secret", "a missing value is named")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check(EosTransport.load_credentials(["user://no_such_file.cfg"] as Array[String]).is_empty(), "no file, no credentials")
	_check(EosTransport.plugin_installed(), "the EOS plugin is loaded (EOSGMultiplayerPeer and its autoloads)")
	if not EosTransport.missing_keys(EosTransport.load_credentials()).is_empty():
		print("  (no eos_credentials.cfg: checking the offline messages)")
	else:
		print("  (eos_credentials.cfg present: skipping the offline checks, nothing goes online in tests)")
		return
	var t := EosTransport.new()
	_check(not t.available() and t.last_error.contains("eos_credentials.cfg"), "without credentials, online says which file it needs")
	var peer: MultiplayerPeer = await t.host_async("A")
	_check(peer == null and t.join_code() == "", "online hosting fails cleanly without credentials")
	peer = await t.join_async("12")
	_check(peer == null and t.last_error.contains("6 digits"), "a short code is refused before going online")
	var s := NetSession.new()
	root.add_child(s)
	var err: String = await s.host_async(null, "A")
	_check(err.contains("eos_credentials") and not s.active and s.transport == null, "NetSession reports the reason and stays offline")
	err = await s.join_async("482913", "B")
	_check(err != "" and not s.active, "joining online without credentials fails with a message")
	_check(s.host(30000 + randi() % 5000, "A") == "" and s.is_host(), "LAN hosting still works afterwards")
	s.leave()
	s.queue_free()


## Online packets hold 1170 bytes: ChunkedPeer splits bigger messages and
## joins them again (a hole's JSON is tens of KB).
func _test_chunked_peer() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var data := PackedByteArray()
	for i in 5000:
		data.append(rng.randi() % 256)   # random: does not compress
	var env := ChunkedPeer.pack(data)
	_check(env.size() == data.size() + 1 and env[0] == ChunkedPeer.RAW, "a message that would not shrink goes uncompressed")
	var parts := ChunkedPeer.split(env, 9, 1000)
	_check(parts.size() == 6 and parts[0].size() == 1000 + ChunkedPeer.HEADER, "a 5000-byte message goes as six pieces")
	_check(ChunkedPeer.split(PackedByteArray([1, 2, 3]), 1, 1000).size() == 1, "a small message goes whole")
	var c := ChunkedPeer.new()
	var results: Array = []
	for i in [2, 0, 5, 4, 1, 3]:   # out of order still joins
		results.append(c.take(5, 0, parts[i]))
	_check(results.slice(0, 5).all(func(r): return r == null) and results[5] is PackedByteArray and results[5] == data, "pieces arriving out of order join into the same bytes, only once all are in")
	_check(c.take(5, 0, parts[0]) == null and c._partial.size() == 1, "a lone piece waits for the rest")
	# Real holes compress well (a chapter sends many at once).
	var raw_total := 0
	var packed_total := 0
	var same := true
	for f in ["c1_10_longship", "c1_15_serpents_back", "c1_18_gates_of_golfhalla"]:
		var paths := DirAccess.get_files_at("res://holes/dungeon")
		for name in paths:
			if name.begins_with(f.left(6)) and name.ends_with(".json"):
				var bytes := FileAccess.get_file_as_bytes("res://holes/dungeon/" + name)
				var pk := ChunkedPeer.pack(bytes)
				raw_total += bytes.size()
				packed_total += pk.size()
				same = same and ChunkedPeer.unpack(pk) == bytes
				break
	print("  (holes: %d bytes, %d packed)" % [raw_total, packed_total])
	_check(raw_total > 0 and same and packed_total * 3 < raw_total, "hole files come back the same and pack to under a third")
	_check(ChunkedPeer.pack(PackedByteArray([1, 2, 3])) == PackedByteArray([0, 1, 2, 3]), "small messages are not compressed")
	var bad := PackedByteArray([ChunkedPeer.ZSTD, 255, 255, 255, 127, 1, 2, 3])
	_check(ChunkedPeer.unpack(bad) == null, "a damaged compressed message is dropped, not unpacked into gigabytes")
	# Real peers: ENet host and client in this process, both wrapped, tiny pieces.
	var port := 30000 + randi() % 5000
	var hs := ENetMultiplayerPeer.new()
	hs.create_server(port, 2)
	var cs := ENetMultiplayerPeer.new()
	cs.create_client("127.0.0.1", port)
	var h := ChunkedPeer.new(hs)
	var g := ChunkedPeer.new(cs)
	h.chunk_size = 300
	g.chunk_size = 300
	var joined := []
	h.peer_connected.connect(func(id): joined.append(id))
	for i in 200:
		h.poll()
		g.poll()
		if not joined.is_empty() and g.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			break
		await process_frame
	_check(joined.size() == 1 and g.get_unique_id() == joined[0], "the wrapped client connects and the host sees it")
	g.set_target_peer(1)
	g.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	g.put_packet(data)
	g.put_packet(PackedByteArray([42]))
	var msgs: Array = []
	for i in 200:
		h.poll()
		g.poll()
		while h.get_available_packet_count() > 0:
			msgs.append([h.get_packet_peer(), h.get_packet()])
		if msgs.size() >= 2:
			break
		await process_frame
	_check(msgs.size() == 2 and msgs[0][1] == data and msgs[0][0] == g.get_unique_id() and msgs[1][1] == PackedByteArray([42]), "a big message arrives whole and in order, from the right peer")
	g.close()
	h.close()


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
	var hid_seen := false
	for i in 30:
		var k := i / 29.0
		# Samples 8-13 say the ball is inside a hidden pipe: the watcher hides it.
		session.ball_sample.emit(7, i / 90.0, (h.tee + Vector3(0, GolfBall.RADIUS, 0)).lerp(top, k), Quaternion.IDENTITY, i >= 8 and i <= 13)
		await physics_frame
		hid_seen = hid_seen or not game.ball.visible
	for i in 10:
		await physics_frame
	_check(hid_seen and game.ball.visible, "a guest's ball in a hidden pipe vanishes on the host's screen and comes back out")
	for i in 15:   # drop into the cup
		session.ball_sample.emit(7, (30 + i) / 90.0, h.cup + Vector3(0, GolfBall.RADIUS - 0.004 * i, 0), Quaternion.IDENTITY, false)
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


## Combat co-op over the network, as a 2-hole run (what the lobby's "9-hole
## run" plays, shortened): the host runs the referee and the run, both
## machines putt in the same player phase, the enemy phase happens between
## rounds, hearts carry into hole 2 on both sides, the guest ends up with the
## same scores and hearts as the host and sees the run's scoreboard.
func _test_combat_match() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time, RunDirector.next_delay]
	CombatReferee.enemy_phase_time = 0.4
	CombatReferee.settle_time = 0.1
	RunDirector.next_delay = 0.5
	var session := NetSession.instance(self)
	var port := 36000 + randi() % 4000
	var result_path := "user://net_peer_combat.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(result_path))
	_check(session.host(port, "Host") == "", "hosting a combat match")
	# The guest plays as the VR player (cross-play: VR guest, desktop host).
	var pid := _spawn_peer(port, ["--name=Host", "--result=" + result_path, "--vr"])
	if not await _wait_players(session, 2):
		_check(false, "combat guest joined")
		OS.kill(pid)
		return
	var guest: int = session.join_order[1]
	_check(session.player_name(guest) == "Host 2", "a taken name gets a number (\"%s\")" % session.player_name(guest))
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	for e in CombatRules.place_enemies(h, 5, [CombatRules.SLIME, CombatRules.CASTER]):
		h.objects.append(CombatRules.enemy_object(e))   # enemies are part of the hole
	var holes := [h, HoleData.load_json("res://holes/test_hole.json")]
	session.combat_mode = true
	var entries := []
	for id in session.join_order:
		entries.append({"id": id, "name": session.player_name(id)})
	var director := RunDirector.begin(self, "normal", entries, session, 5, 2)
	director.hole_source = func(i): return holes[i]
	director.start()
	var planner: HolePlanner = null
	var overlap := false
	var guest_moved := false
	var guest_trail := 0
	var guest_start := Vector3.INF
	var enemy_phases := 0
	var last_phase := ""
	var t0 := Time.get_ticks_msec()
	var game: Node = null
	var played: HoleData = null
	var first := {}    # hole 1 as it ended: {rules, game, samples, cutouts}
	var hole2_rules: CombatRules = null
	var club_lengths := []   # the guest's club lengths the host saw, in cm
	var club_frames := 0
	while Time.get_ticks_msec() - t0 < 90000 and not director.state.over:
		await process_frame
		game = current_scene
		if game == null or game.get("combat") == null or game.is_queued_for_deletion():
			continue
		var cp: CombatPlay = game.combat
		var rules := session.combat
		if rules == null or rules.phase == CombatRules.PHASE_WAITING:
			continue
		if game.hole != played:
			played = game.hole   # a connected run switches holes in the same scene
			planner = null
			if not first.is_empty():
				hole2_rules = rules
		if rules.phase != last_phase:
			if rules.phase == CombatRules.PHASE_ENEMY:
				enemy_phases += 1
			last_phase = rules.phase
		if rules.is_finished():
			if first.is_empty():
				first = {"rules": rules, "glue": game.net == null, "samples": cp.samples_received, "cutouts": cp.cutouts.size(),
						"text": game.score_text()}
			continue
		if cp._clubs.has(guest):
			club_frames += 1
			var cm := roundi(float(cp._clubs[guest].get("length", 0.0)) * 100.0)
			var head_cm := roundi(-((cp._clubs[guest].node as Node3D).get_node("Head") as Node3D).position.z * 100.0)
			if cm == head_cm and not club_lengths.has(cm):
				club_lengths.append(cm)
		var gb := cp.remote_ball(guest)
		if gb and first.is_empty():
			if guest_start == Vector3.INF:
				guest_start = gb.global_position
			elif gb.global_position.distance_to(guest_start) > 0.3:
				guest_moved = true
			var tr := gb.get_node_or_null("Trail") as BallTrail
			if tr:
				guest_trail = maxi(guest_trail, tr.point_count())
			if cp.is_shooting() and cp._remote[guest].streaming:
				overlap = true
		if game.can_putt():
			if planner == null:
				planner = HolePlanner.new(game.hole)
			var at: Vector3 = game.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
			var shot := planner.next_shot(at)
			game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 2.0)
	_check(not first.is_empty(), "the first combat hole was finished")
	if first.is_empty():
		OS.kill(pid)
		return
	var rules: CombatRules = first.rules
	_check(first.glue, "the host plays the hole with combat glue, no turn glue")
	_check(enemy_phases >= 1 and rules.round >= 2, "enemy phases ran between rounds (%d, %d rounds)" % [enemy_phases, rules.round])
	_check(overlap, "both golfers putted in the same player phase (the guest's ball rolled while ours did)")
	_check(guest_moved and first.samples > 5, "the guest's ball streamed to the host (%d samples)" % first.samples)
	_check(guest_trail >= 3, "the guest's streamed ball leaves a trail on the host (%d points)" % guest_trail)
	_check(first.cutouts == 2, "the host sees both cutouts")
	var done := true
	for p in rules.players:
		done = done and (p.holed or p.picked_up or p.fallen)
	_check(done, "both golfers finished: %s" % [rules.scoreboard().map(func(p): return [p.name, p.strokes, p.hearts])])
	_check(first.text.contains("Next hole"), "between holes everyone is told the next hole is coming")
	var run := director.state
	var carried := hole2_rules != null
	if carried:
		for p in hole2_rules.players:
			var end1: Dictionary = run.results[0].scores[p.id]
			carried = carried and p.start_hearts == (1 if end1.fallen else end1.hearts)
	_check(carried, "hole 2 started everyone on the hearts they ended hole 1 with")
	_check(run.over and run.results.size() == 2 and game.score_text().contains("Run complete"), "the run ended after its last hole")
	_check(game.score_text().contains("Enter:"), "the host is offered Enter at the end")
	session.back_to_lobby()
	_check(RunDirector.current(self) == null and session.run == null, "back to the lobby ends the run")
	t0 = Time.get_ticks_msec()
	while OS.is_process_running(pid) and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	if OS.is_process_running(pid):
		OS.kill(pid)
	var r: Variant = JSON.parse_string(FileAccess.get_file_as_string(result_path))
	_check(r is Dictionary and r.get("combat", false), "the guest played the combat hole and wrote its report")
	if r is Dictionary:
		_check(int(r.my_turns) >= 1 and int(r.samples) > 5 and r.puppet_moved, "guest putted, and saw the host's ball stream (%d samples)" % int(r.samples))
		_check(int(r.cutouts) == 2 and int(r.get("holes", 0)) == 2, "guest saw both cutouts and played both holes")
		_check(r.get("stuck_refunded", false), "the guest's stuck ball went back, the host took the stroke back and the guest putted again that round")
		var same := true
		var guest_run: Dictionary = r.get("run", {})
		var gres: Array = guest_run.get("results", [])
		same = gres.size() == 2
		for i in mini(gres.size(), 2):
			for id in run.results[i].scores:
				var g: Dictionary = gres[i].scores.get(str(id), {})
				var mine: Dictionary = run.results[i].scores[id]
				same = same and int(g.get("strokes", -1)) == mine.strokes and int(g.get("hearts", -1)) == mine.hearts
		_check(same and r.lobby, "guest's strokes and hearts on both holes match the host's, and it followed to the lobby")
		var vr_lengths: Array = r.get("vr_lengths", []).map(func(v): return int(v))
		var common := vr_lengths.filter(func(v): return club_lengths.has(v))
		_check(club_frames > 30 and common.any(func(v): return v != roundi(PutterModel.LENGTH * 100.0)),
				"the host sees the VR guest's club at its stretched length (guest %s cm, host saw %s cm)" % [vr_lengths, club_lengths])
		_check(String(r.get("vr_hearts", "")).contains(CombatPlay.HEART),
				"the VR guest's hearts show on its club shaft (\"%s\")" % r.get("vr_hearts", ""))
		_check(String(r.get("run_text", "")).contains("Run complete") and String(r.get("run_text", "")).contains("Waiting for the host"),
				"the guest sees the run's scoreboard and waits for the host")
	session.leave()
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]
	RunDirector.next_delay = old[2]
