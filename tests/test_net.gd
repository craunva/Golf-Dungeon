extends SceneTree
## Multiplayer tests:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_net.gd
## The ENet and online (EOS) transports, room names, ChunkedPeer, the
## moving-part clock sync, late join and rejoin rules, then real matches
## against a second copy of the game (tests/net_peer.gd) joining over
## 127.0.0.1: a match in rounds (both putt at the same
## time each round, enemy phases run on the host, both sides end with the
## same strokes and hearts, back to the hall), the room in the
## mead hall (what the host picks there starts for everyone), and a guest who joins a match
## already under way, drops out mid-hole and comes back as themselves.
## (The turn-based mode and its tests were removed 2026-12-13.)

var failures := 0
var _ghost_colliders := 0


func _initialize() -> void:
	_run.call_deferred()


const NET_SETTINGS := "user://test_net_settings.cfg"


func _run() -> void:
	NetSession.settings_path = NET_SETTINGS   # the install id: never the player's file
	_test_transport()
	_test_room_names()
	_test_late_rules()
	await _test_eos_transport()
	await _test_chunked_peer()
	_test_clock_sync()
	await _test_status_text()
	await _test_combat_match()
	await _test_late_join_and_rejoin()
	await _test_hall()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(NET_SETTINGS))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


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
	_check(NetTransport.create("eos").kind() == "eos", "the online transport is EOS")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var codes_ok := true
	for i in 50:
		var c := OnlineRooms.make_code(rng)
		codes_ok = codes_ok and c.length() == OnlineRooms.CODE_LENGTH and OnlineRooms.clean_code(c) == c
		for ch in c:
			codes_ok = codes_ok and OnlineRooms.CODE_ALPHABET.contains(ch)
	_check(codes_ok, "random room names are 6 letters or digits without 0, O, 1 or I")
	_check(OnlineRooms.bucket_for("GOLF42") == "golfdungeon-p%d-GOLF42" % NetSession.PROTOCOL, "the lobby bucket carries the protocol, so mismatched builds never meet")
	# Credentials file: the example has the keys but no values.
	var ex := OnlineRooms.load_credentials(["res://eos_credentials.example.cfg"] as Array[String])
	_check(ex.size() == OnlineRooms.CREDENTIAL_KEYS.size() and OnlineRooms.missing_keys(ex).size() == OnlineRooms.CREDENTIAL_KEYS.size(), "the example credentials file lists every key, all empty")
	var path := "user://test_eos_creds.cfg"
	var cfg := ConfigFile.new()
	for k in OnlineRooms.CREDENTIAL_KEYS:
		cfg.set_value("eos", k, "x")
	cfg.set_value("eos", "client_secret", "")
	cfg.save(path)
	var got := OnlineRooms.load_credentials([path] as Array[String])
	_check(", ".join(OnlineRooms.missing_keys(got)) == "client_secret", "a missing value is named")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check(OnlineRooms.load_credentials(["user://no_such_file.cfg"] as Array[String]).is_empty(), "no file, no credentials")
	_check(OnlineRooms.plugin_installed(), "the EOS plugin is loaded (EOSGMultiplayerPeer and its autoloads)")
	if not OnlineRooms.missing_keys(OnlineRooms.load_credentials()).is_empty():
		print("  (no eos_credentials.cfg: checking the offline messages)")
	else:
		print("  (eos_credentials.cfg present: skipping the offline checks, nothing goes online in tests)")
		return
	var t := NetTransport.create("eos")
	_check(not t.available() and t.last_error.contains("eos_credentials.cfg"), "without credentials, online says which file it needs")
	var peer: MultiplayerPeer = await t.host_async({"name": "A", "room": ""})
	_check(peer == null and t.join_code() == "", "online hosting fails cleanly without credentials")
	peer = await t.join_async("12")
	_check(peer == null and t.last_error.contains("6 letters"), "a short room name is refused before going online")
	var s := NetSession.new()
	root.add_child(s)
	var err: String = await s.host_async("", "A")
	_check(err.contains("eos_credentials") and not s.active and s.transport == null, "NetSession reports the reason and stays offline")
	err = await s.join_async("482913", "B")
	_check(err != "" and not s.active, "joining online without credentials fails with a message")
	_check(s.host(30000 + randi() % 5000, "A") == "" and s.is_host(), "LAN hosting still works afterwards")
	s.leave()
	s.queue_free()



## Room names: the host may pick one (6 letters or digits, any case), guests
## type it in the same field as an IP address; the VR keypad has letters.
func _test_room_names() -> void:
	_check(OnlineRooms.clean_code(" golf 42 ") == "GOLF42" and OnlineRooms.clean_code("G-O-L-F-4-2") == "GOLF42", "typed room names are upper-cased, spaces and dashes dropped")
	_check(OnlineRooms.clean_code("GOLF4") == "" and OnlineRooms.clean_code("GOLF423") == "" and OnlineRooms.clean_code("") == "", "room names of the wrong length are refused")
	var Lobby := load("res://scripts/net/lobby.gd")
	_check(NetSession.lan_address(PackedStringArray(["fe80::1", "127.0.0.1", "172.20.0.1", "10.8.0.2", "192.168.1.20"])) == "192.168.1.20"
			and NetSession.lan_address(PackedStringArray(["127.0.0.1", "172.40.0.1"])) == "", "the host is shown its home network address, not a VPN's")
	_check(Lobby.is_join_code("golf42") and Lobby.is_join_code("482913") and not Lobby.is_join_code("127.0.0.1")
			and not Lobby.is_join_code("10.0.0.5:30001") and not Lobby.is_join_code("localhost"), "the join field tells room names from IP addresses")
	var k1 := NetSession.player_key("Casey")
	_check(k1 == NetSession.player_key(" Casey ") and k1 != NetSession.player_key("Bob") and k1.ends_with(":Casey"),
			"the rejoin key is this install's id plus the name, the same every time")


## Late join and rejoin, the rules side: a late golfer sits out the round
## under way and starts at the tee; a returning golfer keeps strokes, hearts
## and ball under the new id, in the hole and in the run.
func _test_late_rules() -> void:
	var r := CombatRules.new()
	r.setup([{"id": 1, "name": "A"}, {"id": 5, "name": "B"}], Vector3(0, 0, 0), Vector3(0, 0, -10), 3, [])
	r.start()
	r.shot_done(1, 1, Vector3(0, 0, -3), false)
	_check(r.add_player({"id": 9, "name": "Late", "hearts": 2}) and not r.add_player({"id": 9, "name": "Late"}), "a late golfer is added once")
	var late := r.player(9)
	_check(late.pos == r.tee and late.hearts == 2 and late.shot and not r.can_shoot(9), "the late golfer starts at the tee and sits out the round under way")
	_check(Array(r.waiting_on()) == [5], "the round only waits on golfers who were there (%s)" % [r.waiting_on()])
	r.shot_done(5, 1, Vector3(0, 0, -4), false)
	r.enemy_phase()
	r.next_round()
	_check(r.can_shoot(9), "the late golfer plays from the next round")
	r.shot_done(5, 2, Vector3(0, 0, -6), false)
	var b := r.player(5)
	var hearts: int = b.hearts
	r.remove_player(5)
	_check(r.player(5).gone and not r.is_finished(), "a golfer drops out")
	_check(r.rejoin_player(5, 12) and r.player(5).is_empty(), "they come back under their new id")
	var back := r.player(12)
	_check(not back.gone and back.strokes == 2 and back.hearts == hearts and back.pos == Vector3(0, 0, -6) and back.name == "B",
			"back with the same strokes, hearts, ball spot and name")
	_check(not r.rejoin_player(99, 13), "nobody to rejoin as: refused")
	var run := RunState.new()
	run.setup("normal", [{"id": 1, "name": "A"}, {"id": 5, "name": "B"}], 3, 3)
	run.players[1].hearts = 1
	run.results.append({"name": "H1", "par": 3, "scores": {1: {"strokes": 3}, 5: {"strokes": 4}}})
	run.rename_player(5, 12)
	_check(run.player(5).is_empty() and run.entry(12, "B").hearts == 1 and run.results[0].scores.has(12) and not run.results[0].scores.has(5),
			"the run moves their hearts and scores to the new id")
	run.add_player(20, "New")
	_check(run.entry(20, "New").hearts == run.start_hearts, "a late golfer starts the run on full hearts")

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
	_check(game.combat != null and game.combat.session == null, "single player has combat rules but no network glue")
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


## Combat co-op over the network, as a 2-hole run (the hall's "9 random
## holes", shortened): the host runs the referee and the run, both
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
	var seen_path := result_path + ".end"   # net_peer.gd's END_MARK
	DirAccess.remove_absolute(ProjectSettings.globalize_path(seen_path))
	GhostLook.settings_path = "user://test_net_ghost_settings.cfg"
	GhostLook.reload()
	GhostLook.set_current({"body": "wanderer", "cloth": "knit", "hat": "jarl", "club": "axe"})
	_check(session.host(port, "Host") == "", "hosting a combat match")
	# The guest plays as the VR player (cross-play: VR guest, desktop host).
	var pid := _spawn_peer(port, ["--name=Host", "--result=" + result_path, "--vr", "--body=drifter"])
	if not await _wait_players(session, 2):
		_check(false, "combat guest joined")
		OS.kill(pid)
		return
	var guest: int = session.join_order[1]
	_check(session.player_look(guest).body == "drifter", "the guest's ghost body arrives with its hello (%s)" % session.player_look(guest).body)
	var ghost_bodies := []   # what the guest's ghost showed on the host
	var ghost_moved := false
	var ghost_start := Vector3.INF
	_check(session.player_name(guest) == "Host 2", "a taken name gets a number (\"%s\")" % session.player_name(guest))
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	for e in CombatRules.place_enemies(h, 5, [CombatRules.SLIME, CombatRules.CASTER]):
		h.objects.append(CombatRules.enemy_object(e))   # enemies are part of the hole
	var holes := [h, HoleData.load_json("res://holes/test_hole.json")]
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
				first = {"rules": rules, "glue": game.combat.session == session, "samples": cp.samples_received, "cutouts": cp.cutouts.size(),
						"text": game.score_text()}
			continue
		if cp._clubs.has(guest):
			club_frames += 1
			var cm := roundi(float(cp._clubs[guest].get("length", 0.0)) * 100.0)
			var head_cm := roundi(PutterModel.length_of(cp._clubs[guest].node) * 100.0)
			if cm == head_cm and not club_lengths.has(cm):
				club_lengths.append(cm)
		var gg := cp.remote_avatar(guest)
		if gg and is_instance_valid(gg):
			if not ghost_bodies.has(gg.look.body):
				ghost_bodies.append(gg.look.body)
			_ghost_colliders = maxi(_ghost_colliders, gg.find_children("*", "CollisionObject3D", true, false).size())
			if ghost_start == Vector3.INF:
				ghost_start = gg.global_position
			elif gg.global_position.distance_to(ghost_start) > 0.3:
				ghost_moved = true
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
	_check(ghost_bodies.size() >= 1 and ghost_bodies[0] == "drifter", "the host shows the guest as its ghost body (%s)" % [ghost_bodies])
	_check(ghost_bodies.has("little_one"), "the guest's new pick mid-match repaints its ghost on the host (%s)" % [ghost_bodies])
	_check(ghost_moved and _ghost_colliders == 0, "the guest's ghost follows its streamed pose and has no colliders (moved %s, from %s)" % [ghost_moved, ghost_start])
	_check(not first.is_empty(), "the first combat hole was finished")
	if first.is_empty():
		OS.kill(pid)
		return
	var rules: CombatRules = first.rules
	_check(first.glue, "the host plays the hole with the match's network glue")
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
	# A host reads the scoreboard before pressing Enter. Sent in the same
	# breath as the run's end, "to the hall" clears the guest's run before
	# its next frame can look at it (a slow guest then reported no run and no
	# scoreboard: the suite's old 1-in-2 failure beside other suites). So
	# hold the hall until the guest says it has read the scoreboard.
	t0 = Time.get_ticks_msec()
	while not FileAccess.file_exists(seen_path) and Time.get_ticks_msec() - t0 < 15000:
		await process_frame
	_check(FileAccess.file_exists(seen_path), "the guest read the run's scoreboard while the host stayed on it")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(seen_path))
	session.back_to_hall()
	_check(RunDirector.current(self) == null and session.run == null, "back to the hall ends the run")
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
		_check(r.get("host_body", "") == "wanderer" and r.get("host_ghost_body", "") == "wanderer",
				"the guest sees the host's ghost body (%s, ghost %s)" % [r.get("host_body", ""), r.get("host_ghost_body", "")])
		_check(r.get("host_club", "") == "axe" and r.get("host_wears", "") == "knit jarl", "and the host's club, sheet and helmet (%s, %s)" % [r.get("host_club", ""), r.get("host_wears", "")])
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
		_check(same and r.hall, "guest's strokes and hearts on both holes match the host's, and it followed to the mead hall")
		var vr_lengths: Array = r.get("vr_lengths", []).map(func(v): return int(v))
		var common := vr_lengths.filter(func(v): return club_lengths.has(v))
		_check(club_frames > 30 and common.any(func(v): return v != roundi(PutterModel.LENGTH * 100.0)),
				"the host sees the VR guest's club at its stretched length (guest %s cm, host saw %s cm)" % [vr_lengths, club_lengths])
		_check(String(r.get("vr_hearts", "")).contains(CombatPlay.HEART),
				"the VR guest's hearts show on its club shaft (\"%s\")" % r.get("vr_hearts", ""))
		_check(String(r.get("run_text", "")).contains("Run complete") and String(r.get("run_text", "")).contains("Waiting for the host"),
				"the guest sees the run's scoreboard and waits for the host")
	session.leave()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GhostLook.settings_path))
	GhostLook.settings_path = "user://settings.cfg"
	GhostLook.reload()
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]
	RunDirector.next_delay = old[2]


## A guest joins a match already under way (it gets the hole and plays from
## the next round), putts once, drops out mid-hole, joins again and finishes
## as the same golfer (strokes kept, under the new peer id).
func _test_late_join_and_rejoin() -> void:
	var session := NetSession.instance(self)
	var port := 43000 + randi() % 3000
	var result_path := "user://net_peer_late.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(result_path))
	_check(session.host(port, "Host") == "", "hosting for late join")
	session.start_match(HoleData.load_json("res://holes/crypt_sampler.json"))   # long enough not to hole in one
	var t0 := Time.get_ticks_msec()
	while (session.combat == null or session.combat.phase == CombatRules.PHASE_WAITING) and Time.get_ticks_msec() - t0 < 10000:
		await process_frame
	_check(session.combat != null and session.combat.phase == CombatRules.PHASE_PLAYER, "the host's match is under way alone")
	var pid := _spawn_peer(port, ["--name=Late", "--leave-after=1", "--rejoin", "--result=" + result_path])
	var first_id := 0
	var second_id := 0
	var dropped := false
	var strokes_before := -1
	var strokes_back := -1
	var planner: HolePlanner = null
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		var rules := session.combat
		var game := current_scene
		if rules == null or game == null or game.get("combat") == null:
			continue
		for p in rules.players:
			if p.name == "Late":
				if first_id == 0:
					first_id = p.id
				elif p.id != first_id and second_id == 0:
					second_id = p.id
					strokes_back = p.strokes
				if p.id == first_id and p.gone and not dropped:
					dropped = true
					strokes_before = p.strokes
		if rules.is_finished():
			break
		# The host putts only while the guest is in (so the hole waits for
		# them), and only nudges its ball until the guest is back (holing out
		# would leave the guest alone, and the hole would end when they drop).
		var guest := rules.player(second_id if second_id else first_id)
		if not guest.is_empty() and not guest.gone and game.can_putt():
			if second_id == 0:
				game.take_putt(game.hole.cup - game.ball.global_position, 0.35)
				continue
			if planner == null:
				planner = HolePlanner.new(game.hole)
			var at: Vector3 = game.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
			var shot := planner.next_shot(at)
			game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 2.0)
	_check(first_id != 0, "the late guest was added to the match under way")
	_check(dropped and strokes_before >= 1, "the guest putted, then dropped out (%d strokes)" % strokes_before)
	_check(second_id != 0 and strokes_back == strokes_before, "the guest came back as themselves with the same strokes (%d)" % strokes_back)
	var rules := session.combat
	_check(rules != null and rules.is_finished() and rules.player(first_id).is_empty() and not rules.player(second_id).get("gone", true),
			"the hole finished with the returned guest in it once")
	session.back_to_hall()
	t0 = Time.get_ticks_msec()
	while OS.is_process_running(pid) and Time.get_ticks_msec() - t0 < 15000:
		await process_frame
	if OS.is_process_running(pid):
		OS.kill(pid)
	var r: Variant = JSON.parse_string(FileAccess.get_file_as_string(result_path))
	_check(r is Dictionary and r.joined and r.rejoined and int(r.my_turns) >= 2, "the guest's side: joined late, rejoined, putted again")
	session.leave()


## The room in the mead hall (Casey, 2026-12-26): hosting and joining from the
## multiplayer menu both land there, the two see each other's ghosts, a guest
## can't pick, the host's pick starts for both, and both come back.
func _test_hall() -> void:
	print("The room in the mead hall")
	var session := NetSession.instance(self)
	var port := 46500 + randi() % 3000
	var result_path := "user://net_peer_hall.json"
	var ready_path := result_path + ".end"
	for p in [result_path, ready_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	if current_scene:
		current_scene.queue_free()
	var lobby: Node = load("res://lobby.tscn").instantiate()
	root.add_child(lobby)
	current_scene = lobby
	await process_frame
	_check(lobby.host_game(port) == "", "hosting from the multiplayer menu")
	var in_hall := func(): return current_scene != null and current_scene.get("stations") != null and current_scene.get("party") != null
	_check(await _until(in_hall), "puts the host in the mead hall")
	var hub := current_scene
	_check(hub.hub_text().contains("1 player.") and hub.station_prompt(hub.station("guests")).contains("room"), "the hall says the room is open")
	var pid := _spawn_peer(port, ["--name=Freya", "--hall", "--result=" + result_path])
	_check(await _until(func(): return hub.party.golfers.size() == 1), "the guest who joined stands in the hall as a ghost")
	if hub.party.golfers.size() == 1:
		var ghost: Node3D = hub.party.golfers.values()[0].ghost
		var apart: float = Vector2(ghost.global_position.x - hub.spawn_point.x, ghost.global_position.z - hub.spawn_point.z).length()
		_check(apart > 0.5 and apart < 1.5, "beside the host, not inside them (%.1f m)" % apart)
	hub.open_panel("guests")
	_check(hub.panel_button("LeaveRoom") != null and hub.hub_text().contains("2 players"), "the guest stone shows the room")
	hub.close_panel()
	_check(await _until(func(): return FileAccess.file_exists(ready_path)), "the guest looked round")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ready_path))
	# The boss alone, from the campaign map: a run of one hole.
	var c: ChapterDef = ChapterDef.all()[0].practice("last")
	hub._launch("run", {"chapter": c, "mode": "easy"})
	_check(session.preparing and current_scene == hub, "the host picks: everyone waits in the hall while it is built")
	hub._launch("run", {"chapter": null, "mode": "easy"})
	_check(session.run != null and session.run.length == 1, "a second pick meanwhile does not replace it")
	_check(await _until(func(): return session.combat != null and session.combat.phase != CombatRules.PHASE_WAITING, 60.0),
			"the match started for both")
	_check(session.combat != null and session.combat.players.size() == 2 and session.combat.players[0].hearts == RunState.MODES["easy"] and not session.preparing,
			"with the hearts picked")
	await create_timer(1.0, true, false, true).timeout   # long enough on the hole for the guest to see it
	session.back_to_hall()
	_check(await _until(in_hall), "after it the host is back in the hall")
	hub = current_scene
	await _until(func(): return FileAccess.file_exists(ready_path))
	_check(await _until(func(): return hub.party.golfers.size() == 1), "and so is the guest")   # their first pose may still be on its way
	_check(session.can_pick(), "and the host can pick again")
	hub.leave_room()
	_check(not session.active and hub.party == null and current_scene == hub, "closing the room leaves the host in the hall")
	await _until(func(): return not OS.is_process_running(pid))
	if OS.is_process_running(pid):
		OS.kill(pid)
	var r: Variant = JSON.parse_string(FileAccess.get_file_as_string(result_path))
	print("  (guest: %s)" % [r])
	_check(r is Dictionary and r.joined and r.get("sees_host", false), "the guest's side: joining put them in the hall with the host's ghost")
	_check(r is Dictionary and r.get("refused", false) and r.get("told", false), "they could not pick, and were told what was coming")
	_check(r is Dictionary and r.get("playing", false) and r.hall and r.get("alone", false), "they followed to the hole and back, and kept the hall when the room closed")
	for p in [result_path, ready_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _until(ok: Callable, seconds := 30.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not ok.call() and Time.get_ticks_msec() - t0 < seconds * 1000.0:
		await process_frame
	return ok.call()
